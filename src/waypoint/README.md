# Wagonmaster Waypoint

Reports on a Wagonmaster Manifest export. Never contacts Azure.

Two generations live here while Waypoint 1.0 is built:

| Folder or file | What |
| --- | --- |
| `app/` | **Waypoint 1.0**, the inventory report. React and TypeScript, built with Vite into one self contained HTML file. In development; see the [plan](../../docs/waypoint/plan.md). |
| `New-WagonmasterWaypoint.ps1` | 0.x: reads the export and embeds its data in the 0.x template |
| `template/waypoint.html` | 0.x: the preview report, in one file with no dependencies |

## Waypoint 1.0 (app)

```powershell
cd app
npm ci
npm run dev        # local development server
npm run build      # one HTML file in app/dist/index.html
npm test           # tests in tests/waypoint/app
npm run typecheck
```

The build inlines every script and style, so the file opens offline and loads nothing from the network. `npm run check:singlefile` confirms that after a build.

Open `app/dist/index.html` in a browser, then open an export: the run folder Manifest wrote (with `_Manifest.json` and `json/`), its parent folder (Waypoint lists the runs it finds), or a zip of either. Files are read in the browser and only when a view needs them.

To send a small report as one file with the data inside, embed the export in a build:

```powershell
./New-WagonmasterWaypoint.ps1 -ExportPath <export folder> -TemplatePath ./app/dist/index.html -OutputPath ./report.html
```

## Waypoint 0.x

```powershell
./New-WagonmasterWaypoint.ps1 -ExportPath ../../samples/manifest-export -OutputPath ./demo.html -Open
```

Documentation: [Waypoint](../../docs/waypoint/index.md).
