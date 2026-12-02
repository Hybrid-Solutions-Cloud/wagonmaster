import { useEffect, useRef, useState, type ReactElement } from 'react';
import { SECTIONS, findSection, type Section } from './sections';
import { toHash, useRoute } from './router';
import { THEMES, applyTheme, readTheme, saveTheme, type Theme } from './theme';
import { useExport } from './data/ExportContext';
import { OpenExport } from './components/OpenExport';
import { ExportOverview } from './components/ExportOverview';
import { InventorySummary } from './components/InventorySummary';
import { DetailPage } from './components/DetailPage';
import { SearchBox, SearchPage } from './components/SearchPage';
import { Summary } from './components/sections/Summary';
import { Estate } from './components/sections/Estate';
import { Servers } from './components/sections/Servers';
import { OperatingSystems } from './components/sections/OperatingSystems';
import { ComputeStorage } from './components/sections/ComputeStorage';
import { Databases } from './components/sections/Databases';
import { WebApps } from './components/sections/WebApps';
import { Software } from './components/sections/Software';
import { FileShares } from './components/sections/FileShares';
import { Applications } from './components/sections/Applications';
import { ExportHealth } from './components/sections/ExportHealth';
import { ReportBuilder } from './components/ReportBuilder';
import { ReportPrint } from './components/ReportPrint';

// Sections that are built. The rest show which issue builds them.
const VIEWS: Record<string, (p: { section: Section }) => ReactElement> = {
  summary: Summary, estate: Estate, servers: Servers, 'operating-systems': OperatingSystems, 'compute-storage': ComputeStorage,
  databases: Databases, 'web-apps': WebApps, software: Software, 'file-shares': FileShares, applications: Applications,
  'export-health': ExportHealth,
};

const ISSUES = 'https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/';

export function App() {
  const route = useRoute();
  const sectionId = route[0] ?? '';
  const section = sectionId ? findSection(sectionId) : undefined;
  const path = route.join('/');
  const mainRef = useRef<HTMLElement>(null);
  const first = useRef(true);
  const { state, close } = useExport();
  const project = state.status === 'ready' ? state.source.manifest?.Project ?? state.source.label : null;

  // Move focus to the content after navigation, so keyboard and screen reader users land
  // on the new view instead of staying in the menu.
  useEffect(() => {
    if (first.current) { first.current = false; return; }
    mainRef.current?.focus();
  }, [path]);

  useEffect(() => {
    document.title = (section ? section.title + ' · ' : '') + (project ? project + ' · ' : '') + 'Wagonmaster Waypoint';
  }, [section, project]);

  return (
    <div className="shell">
      <a className="skip" href="#main" onClick={(e) => { e.preventDefault(); mainRef.current?.focus(); }}>Skip to content</a>
      <header className="top">
        <a className="brand" href={toHash([])}>Wagonmaster <strong>Waypoint</strong></a>
        <span className="version">{__WAYPOINT_VERSION__}</span>
        {project ? <span className="project" title="Open export">{project}</span> : null}
        <a className="report-link" href={toHash(['report'])} aria-current={sectionId === 'report' ? 'page' : undefined}>Build a report</a>
        <SearchBox />
        <ThemePicker />
        {state.status === 'ready' && state.source.kind !== 'embedded' ? <button type="button" className="small" onClick={close}>Close export</button> : null}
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
        {!sectionId ? <Start />
          : sectionId === 'item' && route.length === 3 ? <DetailPage type={route[1]} itemKey={route[2]} />
          : sectionId === 'search' ? <SearchPage />
          : sectionId === 'report' ? (route[1] === 'print' ? <ReportPrint /> : <ReportBuilder />)
          : section ? (VIEWS[section.id] ? (() => { const View = VIEWS[section.id]; return <View section={section} />; })() : <SectionPage section={section} />)
          : <NotFound id={sectionId} />}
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
  const { state } = useExport();
  return (
    <section aria-labelledby="start-title">
      <h1 id="start-title">Inventory report</h1>
      <p className="lead">
        Waypoint reports on everything Wagonmaster Manifest exported from an Azure Catalyst project: servers, operating systems,
        databases, web apps, software, file shares and applications. It runs entirely in this browser and sends nothing anywhere.
      </p>
      {state.status === 'ready' ? <><InventorySummary /><ExportOverview source={state.source} /></> : <OpenExport />}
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
