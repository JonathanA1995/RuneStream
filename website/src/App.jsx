import { useEffect } from "react";
import { Routes, Route, useLocation } from "react-router-dom";
import Nav from "./components/Nav.jsx";
import Footer from "./components/Footer.jsx";
import Icons from "./components/Icons.jsx";
import Home from "./pages/Home.jsx";
import Features from "./pages/Features.jsx";
import Setup from "./pages/Setup.jsx";
import Request from "./pages/Request.jsx";
import Terms from "./pages/Terms.jsx";
import Privacy from "./pages/Privacy.jsx";

function ScrollToTop() {
    const { pathname } = useLocation();
    useEffect(() => {
        window.scrollTo(0, 0);
    }, [pathname]);
    return null;
}

export default function App() {
    return (
        <>
            <ScrollToTop />
            <div className="page">
                <Nav />
                <Routes>
                    <Route path="/" element={<Home />} />
                    <Route path="/features" element={<Features />} />
                    <Route path="/setup" element={<Setup />} />
                    <Route path="/request" element={<Request />} />
                    <Route path="/terms" element={<Terms />} />
                    <Route path="/privacy" element={<Privacy />} />
                </Routes>
                <Footer />
            </div>
            <Icons />
        </>
    );
}
