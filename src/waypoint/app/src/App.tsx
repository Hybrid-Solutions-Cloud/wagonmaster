import { useEffect, useRef, useState } from 'react';
import { SECTIONS, findSection, type Section } from './sections';
import { toHash, useRoute } from './router';
import { THEMES, applyTheme, readTheme, saveTheme, type Theme } from './theme';

const ISSUES = 'https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/';

export function App() {
  const route = useRoute();
  const sectionId = route[0] ?? '';
  const section = sectionId ? findSection(sectionId) : undefined;
  const mainRef = useRef<HTMLElement>(null);
  const first = useRef(true);

  // Move focus to the content after navigation, so keyboard and screen reader users land
  // on the new view instead of staying in the menu.
  useEffect(() => {
    if (first.current) { first.current = false; return; }
    mainRef.current?.focus();
  }, [sectionId]);

  useEffect(() => {
    document.title = (section ? section.title + ' · ' : '') + 'Wagonmaster Waypoint';
  }, [section]);

  return (
    <div className="shell">
      <a className="skip" href="#main" onClick={(e) => { e.preventDefault(); mainRef.current?.focus(); }}>Skip to content</a>
      <header className="top">
        <a className="brand" href={toHash([])}>Wagonmaster <strong>Waypoint</strong></a>
        <span className="version">{__WAYPOINT_VERSION__}</span>
        <ThemePicker />
      </header>
      <nav className="side" aria-label="Report sections">
        <ul>
          {SECTIONS.map((s) => (
            <li key={s.id}>
              <a href={toHash([s.id])} aria-current={s.id === sectionId ? 'page' : undefined}>{s.title}</a>
            </li>
          ))}
        </ul>
      </nav>
      <main id="main" ref={mainRef} tabIndex={-1}>
        {!sectionId ? <Start /> : section ? <SectionPage section={section} /> : <NotFound id={sectionId} />}
      </main>
    </div>
  );
}

function ThemePicker() {
  const [theme, setTheme] = useState<Theme>(readTheme);
  const label: Record<Theme, string> = { system: 'System', light: 'Light', dark: 'Dark' };
  return (
    <label className="theme">
      Theme{' '}
      <select value={theme} onChange={(e) => {
        const t = e.target.value as Theme;
        setTheme(t); saveTheme(t); applyTheme(t);
      }}>
        {THEMES.map((t) => <option key={t} value={t}>{label[t]}</option>)}
      </select>
    </label>
  );
}

function Start() {
  return (
    <section aria-labelledby="start-title">
      <h1 id="start-title">Inventory report</h1>
      <p className="lead">
        Waypoint reports on everything Wagonmaster Manifest exported from an Azure Catalyst project: servers, operating systems,
        databases, web apps, software, file shares and applications. It runs entirely in this browser and sends nothing anywhere.
      </p>
      <div className="card notice" role="status">
        <h2>No export loaded</h2>
        <p>This is an early build of Waypoint 1.0. Opening an export folder or zip is being built in <IssueLink n={72} />.</p>
      </div>
      <h2>Sections</h2>
      <ul className="cards">
        {SECTIONS.map((s) => (
          <li key={s.id} className="card">
            <a href={toHash([s.id])}><strong>{s.title}</strong></a>
            <p>{s.summary}</p>
          </li>
        ))}
      </ul>
    </section>
  );
}

function SectionPage({ section }: { section: Section }) {
  return (
    <section aria-labelledby="section-title">
      <h1 id="section-title">{section.title}</h1>
      <p className="lead">{section.summary}</p>
      <div className="card notice" role="status">
        <p>Not built yet. This section is being built in <IssueLink n={section.issue} />.</p>
      </div>
    </section>
  );
}

function NotFound({ id }: { id: string }) {
  return (
    <section aria-labelledby="nf-title">
      <h1 id="nf-title">Page not found</h1>
      <p>There is no section called “{id}”. <a href={toHash([])}>Back to the start</a>.</p>
    </section>
  );
}

function IssueLink({ n }: { n: number }) {
  return <a href={ISSUES + n} target="_blank" rel="noopener noreferrer">issue #{n}</a>;
}
