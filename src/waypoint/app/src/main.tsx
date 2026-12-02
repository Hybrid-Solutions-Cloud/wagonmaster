import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { App } from './App';
import { ExportProvider } from './data/ExportContext';
import { ModelProvider } from './model/ModelContext';
import { applyTheme, readTheme } from './theme';
import './styles.css';

applyTheme(readTheme());
// New-WagonmasterWaypoint.ps1 can embed an export here for small reports that are emailed.
const embedded = document.getElementById('wm-data')?.textContent ?? null;
const root = document.getElementById('root');
if (root) createRoot(root).render(<StrictMode><ExportProvider embedded={embedded}><ModelProvider><App /></ModelProvider></ExportProvider></StrictMode>);
