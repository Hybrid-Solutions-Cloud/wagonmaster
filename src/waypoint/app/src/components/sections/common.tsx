import type { ReactNode } from 'react';
import { useModel } from '../../model/ModelContext';
import type { Model } from '../../model/types';
import { toHash } from '../../router';
import type { Section } from '../../sections';

/** Address of the Servers table filtered by column values, for example { source: 'VMware' }. */
export function serversHref(filters: Record<string, string>): string {
  return toHash(['servers'], Object.fromEntries(Object.entries(filters).map(([k, v]) => [`servers.f.${k}`, v || '(blank)'])));
}

/** Renders a section once the inventory is ready, with the usual title and lead. */
export function SectionFrame({ section, children }: { section: Section; children: (m: Model) => ReactNode }) {
  const state = useModel();
  return (
    <section aria-labelledby="section-title">
      <h1 id="section-title">{section.title}</h1>
      <p className="lead">{section.summary}</p>
      {state.status === 'ready' ? (
        <>
          {state.model.datasetErrors.length ? (
            <div role="alert" className="card error">
              <strong>This view may be incomplete.</strong> {state.model.datasetErrors.length === 1 ? 'A dataset' : `${state.model.datasetErrors.length} datasets`} could not be read, so counts here can be too low:{' '}
              {state.model.datasetErrors.map((e) => e.name).join(', ')}. <a href={toHash([])}>Details on the start page</a>.
            </div>
          ) : null}
          {children(state.model)}
        </>
      )
        : state.status === 'building' ? <p role="status" className="card">Reading the inventory…</p>
        : state.status === 'error' ? <div role="alert" className="card error">Could not read the inventory: {state.message}</div>
        : <p className="card notice">Open an export to see this section. <a href={toHash([])}>Go to the start</a>.</p>}
    </section>
  );
}
