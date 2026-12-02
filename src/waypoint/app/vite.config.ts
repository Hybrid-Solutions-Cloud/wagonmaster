import { defineConfig } from 'vitest/config';
import react from '@vitejs/plugin-react';
import { viteSingleFile } from 'vite-plugin-singlefile';
import { readFileSync } from 'node:fs';

const pkg = JSON.parse(readFileSync(new URL('./package.json', import.meta.url), 'utf8')) as { version: string };

// Builds Waypoint into one self contained HTML file: every script, style and font is inlined,
// so the report opens offline and never loads anything from the network.
export default defineConfig({
  plugins: [react(), viteSingleFile()],
  define: { __WAYPOINT_VERSION__: JSON.stringify(pkg.version) },
  build: { outDir: 'dist', emptyOutDir: true },
  // Tests live in tests/waypoint/app, as for every tool. dedupe makes their bare imports
  // (react, testing library) resolve from this package's node_modules.
  resolve: { dedupe: ['react', 'react-dom', '@testing-library/react', '@testing-library/dom', '@testing-library/user-event'] },
  server: { fs: { allow: ['../../..'] } },
  test: {
    dir: '../../../tests/waypoint/app',
    include: ['**/*.test.tsx'],
    environment: 'jsdom',
    globals: true,
    // Some tests open the whole sample export and every item in it; give them room on slower machines.
    testTimeout: 30000,
  },
});
