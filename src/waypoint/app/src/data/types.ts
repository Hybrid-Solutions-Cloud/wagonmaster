// What Waypoint knows about an opened export. Datasets are loaded only when a view needs them.

export interface ManifestInfo {
  Project?: string;
  ResourceGroup?: string;
  ExportedAtUtc?: string;
  ScriptVersion?: string;
  Areas?: string[];
  SkippedAreas?: string[];
  SampleData?: boolean;
  [key: string]: unknown;
}

export type SummaryRow = Record<string, string>;

export interface DatasetEntry {
  name: string;
  /** Size in bytes of the JSON file, when known. */
  size?: number;
}

export interface ExportSource {
  /** Where the export came from, for display: a folder name, a zip file name, or "embedded". */
  label: string;
  kind: 'folder' | 'zip' | 'embedded';
  manifest: ManifestInfo | null;
  summary: SummaryRow[];
  datasets: DatasetEntry[];
  /** Reads and parses one dataset. Always resolves to an array of records. */
  load(name: string): Promise<unknown[]>;
  /** Rows of _CallLog.csv, one per API call, when the export has it. Read on demand. */
  callLog?: () => Promise<SummaryRow[]>;
}

/** A file inside a folder or zip, read only when needed. */
export interface FileRef {
  /** Path relative to what was opened, with forward slashes. */
  path: string;
  size: number;
  text(): Promise<string>;
}
