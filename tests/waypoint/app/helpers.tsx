// Shared helpers for the Waypoint 1.0 app tests.
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join, relative, resolve } from 'node:path';
import { fireEvent, screen } from '@testing-library/react';
import type { ReactNode } from 'react';
import { ExportProvider as BareProvider } from '../../../src/waypoint/app/src/data/ExportContext';
import { ModelProvider } from '../../../src/waypoint/app/src/model/ModelContext';

(globalThis as Record<string, unknown>).__WAYPOINT_VERSION__ = 'test';

// Vitest runs from src/waypoint/app.
export const repo = resolve(process.cwd(), '../../..');
export const sample = join(repo, 'samples', 'manifest-export');
export const sampleAzl = join(repo, 'samples', 'manifest-export-azure-local');

/** The providers the app runs inside, as in main.tsx. */
export function Providers({ children, embedded }: { children: ReactNode; embedded?: string }) {
  return <BareProvider embedded={embedded}><ModelProvider>{children}</ModelProvider></BareProvider>;
}

/** Files as the browser gives them for <input webkitdirectory>: relative path under the picked folder. */
export function folderFiles(dir: string, under: string): File[] {
  const out: File[] = [];
  const walk = (d: string) => {
    for (const name of readdirSync(d)) {
      const p = join(d, name);
      if (statSync(p).isDirectory()) walk(p);
      else {
        const f = new File([readFileSync(p)], name);
        Object.defineProperty(f, 'webkitRelativePath', { value: (under + '/' + relative(dir, p)).replace(/\\/g, '/') });
        out.push(f);
      }
    }
  };
  walk(dir);
  return out;
}

export function openFolder(files: File[]) {
  fireEvent.change(screen.getByLabelText('Export folder'), { target: { files } });
}
