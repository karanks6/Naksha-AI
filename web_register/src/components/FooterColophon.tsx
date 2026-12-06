import { Link } from 'react-router-dom';

export function FooterColophon() {
  return (
    <footer className="footer-colophon no-print">
      <div className="container footer-inner">
        <div><strong>Naksha AI</strong><span>India’s heritage register</span></div>
        <nav aria-label="Footer navigation">
          <Link to="/">Directory</Link>
          <Link to="/submit">Register a place</Link>
          <Link to="/dashboard">My places</Link>
          <details className="footer-credits">
            <summary>Font licenses</summary>
            <a href={new URL('../../../assets/fonts/DMSans-OFL.txt', import.meta.url).href}>DM Sans</a>
            <a href={new URL('../../../assets/fonts/Newsreader-OFL.txt', import.meta.url).href}>Newsreader</a>
          </details>
        </nav>
      </div>
    </footer>
  );
}
