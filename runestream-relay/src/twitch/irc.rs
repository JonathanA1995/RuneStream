use std::sync::Arc;
use std::time::Duration;

use rand::RngExt;
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::net::TcpStream;
use tokio_rustls::rustls::pki_types::ServerName;
use tokio_rustls::rustls::{ClientConfig, RootCertStore};
use tokio_rustls::TlsConnector;
use tokio_util::sync::CancellationToken;

use crate::models::{ChatBadge, ChatEmote};
use crate::state::ChannelState;

const IRC_HOST: &str = "irc.chat.twitch.tv";
const IRC_PORT: u16 = 6697;
const REFCOUNT_CHECK_INTERVAL: Duration = Duration::from_secs(5);

fn tls_connector() -> TlsConnector {
    let mut root_store = RootCertStore::empty();
    root_store.extend(webpki_roots::TLS_SERVER_ROOTS.iter().cloned());
    let config = ClientConfig::builder()
        .with_root_certificates(root_store)
        .with_no_client_auth();
    TlsConnector::from(Arc::new(config))
}

pub async fn run_chat_reader(
    channel: String,
    channel_state: Arc<ChannelState>,
    cancel: CancellationToken,
) {
    loop {
        if cancel.is_cancelled() {
            return;
        }

        if !channel_state.wants_chat() {
            if sleep_or_cancel(REFCOUNT_CHECK_INTERVAL, &cancel).await {
                return;
            }
            continue;
        }

        match connect_and_read(&channel, &channel_state, &cancel).await {
            Ok(()) => {}
            Err(err) => {
                tracing::warn!(%channel, %err, "twitch irc connection dropped, retrying");
                if sleep_or_cancel(Duration::from_secs(5), &cancel).await {
                    return;
                }
            }
        }
    }
}

async fn sleep_or_cancel(dur: Duration, cancel: &CancellationToken) -> bool {
    tokio::select! {
        _ = tokio::time::sleep(dur) => false,
        _ = cancel.cancelled() => true,
    }
}

async fn connect_and_read(
    channel: &str,
    channel_state: &Arc<ChannelState>,
    cancel: &CancellationToken,
) -> anyhow::Result<()> {
    let tcp = TcpStream::connect((IRC_HOST, IRC_PORT)).await?;
    let connector = tls_connector();
    let server_name = ServerName::try_from(IRC_HOST.to_string())?;
    let tls = connector.connect(server_name, tcp).await?;
    let (read_half, mut write_half) = tokio::io::split(tls);
    let mut lines = BufReader::new(read_half).lines();

    let nick = format!("justinfan{}", rand::rng().random_range(10000..99999));
    write_half
        .write_all(b"CAP REQ :twitch.tv/tags\r\n")
        .await?;
    write_half
        .write_all(format!("NICK {nick}\r\n").as_bytes())
        .await?;
    write_half
        .write_all(format!("JOIN #{}\r\n", channel.to_lowercase()).as_bytes())
        .await?;

    let mut refcount_check = tokio::time::interval(REFCOUNT_CHECK_INTERVAL);

    loop {
        tokio::select! {
            line = lines.next_line() => {
                let Some(line) = line? else { return Ok(()); };
                if line.starts_with("PING") {
                    write_half.write_all(b"PONG :tmi.twitch.tv\r\n").await?;
                    continue;
                }
                if let Some((author, text, colour, badges, emotes)) = parse_privmsg(&line) {
                    channel_state.chat.lock().await.push(author, text, colour, badges, emotes);
                }
            }
            _ = refcount_check.tick() => {
                if !channel_state.wants_chat() {
                    return Ok(());
                }
            }
            _ = cancel.cancelled() => return Ok(()),
        }
    }
}

fn parse_privmsg(
    line: &str,
) -> Option<(
    String,
    String,
    Option<String>,
    Vec<ChatBadge>,
    Vec<ChatEmote>,
)> {
    let mut rest = line;
    let mut tags = None;
    if let Some(stripped) = rest.strip_prefix('@') {
        let (tag_part, after) = stripped.split_once(' ')?;
        tags = Some(tag_part);
        rest = after;
    }

    let rest = rest.strip_prefix(':')?;
    let (prefix, rest) = rest.split_once(' ')?;
    let login = prefix.split('!').next()?.to_string();
    let (command_part, text) = rest.split_once(" :")?;
    if !command_part.starts_with("PRIVMSG") {
        return None;
    }

    let mut colour = None;
    let mut display_name = None;
    let mut badge_tag = None;
    let mut emote_tag = None;
    if let Some(tag_part) = tags {
        for pair in tag_part.split(';') {
            if let Some((key, value)) = pair.split_once('=') {
                if value.is_empty() {
                    continue;
                }
                match key {
                    "color" => colour = Some(value.to_string()),
                    "display-name" => display_name = Some(value.to_string()),
                    "badges" => badge_tag = Some(value),
                    "emotes" => emote_tag = Some(value),
                    _ => {}
                }
            }
        }
    }

    let author = display_name.unwrap_or(login);
    let badges = badge_tag
        .unwrap_or_default()
        .split(',')
        .filter_map(|badge| {
            let (set_id, id) = badge.split_once('/')?;
            Some(ChatBadge {
                set_id: set_id.to_string(),
                id: id.to_string(),
            })
        })
        .collect();
    let emotes = parse_emotes(emote_tag.unwrap_or_default());
    Some((author, text.to_string(), colour, badges, emotes))
}

fn parse_emotes(tag: &str) -> Vec<ChatEmote> {
    let mut emotes = Vec::new();
    for entry in tag.split('/') {
        let Some((id, ranges)) = entry.split_once(':') else {
            continue;
        };
        for range in ranges.split(',') {
            let Some((start, end)) = range.split_once('-') else {
                continue;
            };
            let (Ok(start), Ok(end)) = (start.parse::<usize>(), end.parse::<usize>()) else {
                continue;
            };
            if end >= start {
                emotes.push(ChatEmote {
                    id: id.to_string(),
                    start,
                    end,
                });
            }
        }
    }
    emotes.sort_by_key(|emote| emote.start);
    emotes
}
