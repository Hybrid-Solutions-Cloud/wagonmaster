import { defineConfig } from 'vitepress'

const repositoryUrl = 'https://github.com/Hybrid-Solutions-Cloud/wagonmaster'
const base = '/wagonmaster/'

// ---------------------------------------------------------------------------
// Sidebar building blocks
//
// Wagonmaster is a family of tools. Each tool owns one folder under docs/ and
// one sidebar array here. To add a tool: create docs/<tool>/, add its sidebar
// array, register it in `sidebar` below, and add it to the Tools menu in `nav`.
// ---------------------------------------------------------------------------

const manifestSidebar = [
  {
    text: 'Wagonmaster Manifest',
    items: [
      { text: 'Overview', link: '/manifest/' },
      { text: 'How to use', link: '/manifest/usage' },
      { text: 'Security and access', link: '/manifest/security' },
      { text: 'API reference', link: '/manifest/api-reference' },
      { text: 'Design for open items', link: '/manifest/design' },
    ],
  },
  {
    text: 'Downloads',
    collapsed: true,
    items: [
      { text: 'How to use (Word)', link: '/downloads/wagonmaster-manifest-usage.docx', target: '_self' },
      { text: 'Security and access (Word)', link: '/downloads/wagonmaster-manifest-security.docx', target: '_self' },
      { text: 'API reference (Word)', link: '/downloads/wagonmaster-manifest-api-reference.docx', target: '_self' },
    ],
  },
]

const waypointSidebar = [
  {
    text: 'Wagonmaster Waypoint',
    items: [
      { text: 'Overview', link: '/waypoint/' },
      { text: 'Waypoint 1.0 plan', link: '/waypoint/plan' },
      { text: 'Design for open items', link: '/waypoint/design' },
      { text: 'Live demo (1.0)', link: '/waypoint-1-demo/index.html', target: '_blank' },
      { text: 'Open Waypoint 1.0', link: '/waypoint-1/index.html', target: '_blank' },
      { text: '0.x demo: migrating to Azure', link: '/waypoint-demo/index.html', target: '_blank' },
      { text: '0.x demo: migrating to Azure Local', link: '/waypoint-demo-azure-local/index.html', target: '_blank' },
    ],
  },
]

const trailbossSidebar = [
  {
    text: 'Wagonmaster Trailboss',
    items: [
      { text: 'Overview (planned)', link: '/trailboss/' },
      { text: 'Design (accepted)', link: '/trailboss/design' },
      {
        text: 'Full design (recommended)',
        collapsed: false,
        items: [
          { text: 'Overview', link: '/trailboss/full-design/' },
          { text: 'Core: plan, monitor, run', link: '/trailboss/full-design/core' },
          { text: 'Files and other data', link: '/trailboss/full-design/data-modules' },
          { text: 'Server and file data, one control', link: '/trailboss/full-design/coupled-copy' },
          { text: 'API, console and control', link: '/trailboss/full-design/api-and-console' },
          { text: 'Checks, report, tickets, MCP', link: '/trailboss/full-design/checks-report-tickets-mcp' },
          { text: 'Planning solutions', link: '/trailboss/full-design/planning' },
          { text: 'Azure VMware Solution', link: '/trailboss/full-design/azure-vmware-solution' },
          { text: 'Azure Local', link: '/trailboss/full-design/azure-local' },
          { text: 'Hyper-V', link: '/trailboss/full-design/hyper-v' },
          { text: 'Databases', link: '/trailboss/full-design/databases' },
          { text: 'Lab tests', link: '/trailboss/full-design/lab' },
          { text: 'Build plan', link: '/trailboss/full-design/build-plan' },
          { text: 'Issue coverage', link: '/trailboss/full-design/coverage' },
        ],
      },
      { text: 'Plan builder and check', link: '/trailboss/plan' },
      { text: 'Monitor', link: '/trailboss/monitor' },
      { text: 'Run', link: '/trailboss/run' },
      { text: 'Migration modules', link: '/trailboss/modules' },
      { text: 'Specification', link: '/trailboss/specification' },
      { text: 'Copy check and path script', link: '/trailboss/file-servers' },
      { text: 'Security', link: '/trailboss/security' },
      { text: 'Decision record', link: '/trailboss/decisions' },
      {
        text: 'Research: later work',
        collapsed: true,
        items: [
          { text: 'Overview', link: '/trailboss/research/' },
          { text: 'Azure and target choice', link: '/trailboss/research/vmware-to-azure-and-target-choice' },
          { text: 'Azure VMware Solution', link: '/trailboss/research/azure-vmware-solution' },
          { text: 'Azure Local', link: '/trailboss/research/azure-local' },
          { text: 'Hyper-V', link: '/trailboss/research/hyper-v' },
          { text: 'Databases', link: '/trailboss/research/databases' },
          { text: 'More file modules', link: '/trailboss/research/file-modules' },
          { text: 'Control of Azure Catalyst', link: '/trailboss/research/azure-catalyst-control' },
          { text: 'Later stage', link: '/trailboss/research/later-stage-overview' },
          { text: 'File versions', link: '/trailboss/research/file-versions' },
          { text: 'API hosting and sign in', link: '/trailboss/research/api-hosting-and-sign-in' },
          { text: 'API calls', link: '/trailboss/research/api-calls' },
          { text: 'Console and approvals', link: '/trailboss/research/console-and-approvals' },
          { text: 'Start, pause, retry', link: '/trailboss/research/control-requests' },
          { text: 'Guide and security page', link: '/trailboss/research/guide-and-security-page' },
          { text: 'Application checks', link: '/trailboss/research/application-checks' },
          { text: 'Sign off report', link: '/trailboss/research/signoff-report' },
          { text: 'Ticket tools', link: '/trailboss/research/ticketing' },
          { text: 'Own model and MCP', link: '/trailboss/research/own-model-and-mcp' },
        ],
      },
    ],
  },
]

const projectSidebar = [
  {
    text: 'Project',
    items: [
      { text: 'About', link: '/project/about' },
      { text: 'Roadmap', link: '/project/roadmap' },
      { text: 'Backlog plans', link: '/project/backlog-plans' },
      { text: 'Design coverage', link: '/project/coverage' },
      { text: 'Azure Catalyst facts', link: '/project/azure-catalyst-facts' },
      { text: 'Changelog', link: '/project/changelog' },
      { text: 'License', link: '/project/license' },
    ],
  },
]

export default defineConfig({
  base,
  title: 'Wagonmaster',
  description: 'Free, open source tools for migrations to Azure and Azure Local: get the data out of Azure Catalyst, report on it, and plan the move. Running and monitoring it is planned.',
  lang: 'en-US',
  cleanUrls: true,
  lastUpdated: true,

  markdown: {
    // A ```mermaid block becomes a diagram, drawn in the browser by theme/Mermaid.vue.
    config: (md) => {
      const fence = md.renderer.rules.fence!
      md.renderer.rules.fence = (tokens, index, options, env, self) => {
        if (tokens[index].info.trim() !== 'mermaid') return fence(tokens, index, options, env, self)
        const code = encodeURIComponent(tokens[index].content).replace(/'/g, '%27')
        return `<Mermaid id="mermaid-${index}" code="${code}" />`
      }
    },
  },

  head: [
    ['link', { rel: 'icon', type: 'image/svg+xml', href: `${base}favicon.svg` }],
    ['link', { rel: 'icon', type: 'image/png', sizes: '32x32', href: `${base}favicon-32x32.png` }],
    ['link', { rel: 'icon', type: 'image/png', sizes: '16x16', href: `${base}favicon-16x16.png` }],
    ['link', { rel: 'shortcut icon', href: `${base}favicon.ico` }],
    ['link', { rel: 'apple-touch-icon', sizes: '180x180', href: `${base}apple-touch-icon.png` }],
    ['link', { rel: 'manifest', href: `${base}site.webmanifest` }],
    ['meta', { name: 'theme-color', content: '#0b2a4a' }],
  ],

  sitemap: {
    hostname: 'https://labs.hybridsolutions.cloud/wagonmaster/',
  },

  themeConfig: {
    logo: {
      src: '/assets/images/wagonmaster-icon.svg',
      alt: 'Wagonmaster',
    },
    siteTitle: 'Wagonmaster',

    nav: [
      { text: 'Home', link: '/' },
      { text: 'Start here', link: '/start-here' },
      {
        text: 'Tools',
        items: [
          { text: 'Manifest: project data export', link: '/manifest/' },
          { text: 'Waypoint: report', link: '/waypoint/' },
          { text: 'Trailboss: plan, run and monitor (planned)', link: '/trailboss/' },
          { text: 'Waypoint 1.0 live demo', link: '/waypoint-1-demo/index.html', target: '_blank' },
          { text: 'Roadmap', link: '/project/roadmap' },
        ],
      },
      { text: 'Project', link: '/project/about' },
    ],

    sidebar: {
      '/manifest/': manifestSidebar,
      '/waypoint/': waypointSidebar,
      '/trailboss/': trailbossSidebar,
      '/project/': projectSidebar,
    },

    search: {
      provider: 'local',
    },

    outline: {
      level: [2, 3],
    },

    editLink: {
      pattern: `${repositoryUrl}/edit/main/docs/:path`,
      text: 'Edit this page on GitHub',
    },

    lastUpdated: {
      text: 'Last updated',
    },

    docFooter: {
      prev: 'Previous page',
      next: 'Next page',
    },

    socialLinks: [
      { icon: 'github', link: repositoryUrl },
    ],

    footer: {
      message: 'Released under the MIT License.',
      copyright: 'Copyright © Hybrid Solutions Cloud contributors',
    },
  },
})
