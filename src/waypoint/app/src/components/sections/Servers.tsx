import type { Section } from '../../sections';
import { DataTable } from '../DataTable';
import { serverColumns } from '../columns';
import { SectionFrame } from './common';

export function Servers({ section }: { section: Section }) {
  return (
    <SectionFrame section={section}>
      {(m) => (
        <>
          <p className="fine">Select a server for its disks, network adapters, databases, web apps, software, file shares and applications. Use Columns to show more fields.</p>
          <DataTable rows={m.servers} columns={serverColumns} rowKey={(s) => s.key} caption="Servers" stateKey="servers" defaultSort={{ id: 'name', dir: 'asc' }} height={680} />
        </>
      )}
    </SectionFrame>
  );
}
