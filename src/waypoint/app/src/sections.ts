// The report's sections, in menu order. Each is target neutral inventory (Phase I).
// `issue` is the GitHub issue that builds it, shown until the section exists.
export interface Section {
  id: string;
  title: string;
  summary: string;
  issue: number;
}

export const SECTIONS: Section[] = [
  { id: 'summary', title: 'Summary', summary: 'Counts and totals across the estate.', issue: 75 },
  { id: 'estate', title: 'Estate', summary: 'Discovery sites, appliances, vCenter servers, Hyper-V hosts and clusters, physical sources.', issue: 75 },
  { id: 'servers', title: 'Servers', summary: 'Every VM and physical server, with disks, network adapters and IP addresses.', issue: 75 },
  { id: 'operating-systems', title: 'Operating systems', summary: 'Versions in use, support status, end of support and extended security update dates.', issue: 75 },
  { id: 'compute-storage', title: 'Compute and storage', summary: 'Distributions of cores, memory and disk, provisioned storage by site and host.', issue: 75 },
  { id: 'databases', title: 'Databases', summary: 'SQL Server instances, databases and availability groups; Oracle, PostgreSQL and MongoDB.', issue: 76 },
  { id: 'web-apps', title: 'Web apps', summary: 'IIS and Tomcat web apps and web servers.', issue: 76 },
  { id: 'software', title: 'Software', summary: 'Installed products and publishers, with the servers each runs on.', issue: 76 },
  { id: 'file-shares', title: 'File shares', summary: 'Discovered file shares and their sizes.', issue: 76 },
  { id: 'applications', title: 'Applications', summary: 'Application groups discovered by Azure Catalyst, with their members.', issue: 76 },
  { id: 'export-health', title: 'Export health', summary: 'Which datasets were exported, failed or denied, and field coverage.', issue: 77 },
];

export const DEFAULT_SECTION = SECTIONS[0].id;

export function findSection(id: string): Section | undefined {
  return SECTIONS.find((s) => s.id === id);
}
