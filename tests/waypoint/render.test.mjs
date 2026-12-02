import assert from 'node:assert/strict';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { JSDOM } from 'jsdom';
import { buildReport } from './build-report.mjs';
import { readFileSync, writeFileSync, mkdtempSync, cpSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';

const root = fileURLToPath(new URL('../../', import.meta.url));
const template = root + 'src/waypoint/template/waypoint.html';
const sample = root + 'samples/manifest-export';
const sampleAzl = root + 'samples/manifest-export-azure-local';

async function load(html) {
  const errors = [];
  const dom = new JSDOM(html, { runScripts: 'dangerously', pretendToBeVisual: true, url: 'https://example.invalid/waypoint.html' });
  dom.window.addEventListener('error', (e) => errors.push(e.message));
  if (dom.window.document.readyState !== 'complete') {
    await new Promise((resolve) => dom.window.addEventListener('load', resolve));
  }
  return { dom, win: dom.window, doc: dom.window.document, errors };
}
function tileValue(doc, label) {
  const tile = [...doc.querySelectorAll('.tile')].find((t) => t.querySelector('.label').textContent === label);
  return tile ? tile.querySelector('.value').textContent : null;
}

test('renders the overview from the sample export', async () => {
  const { win, doc, errors } = await load(buildReport(sample, template));
  assert.deepEqual(errors, []);
  assert.ok(win.WagonmasterWaypoint, 'report script ran');
  assert.equal(win.WagonmasterWaypoint.machines, 240);
  assert.equal(tileValue(doc, 'Servers discovered'), '240');
  assert.match(doc.title, /iic-migrate/);
  assert.match(doc.querySelector('.banner').textContent, /Sample data/);
  assert.match(tileValue(doc, 'Estimated monthly cost'), /^\$[\d,]+$/);
  assert.ok(doc.querySelectorAll('.stack .seg').length >= 4, 'readiness and support bars drawn');
});

test('every tab draws without error and shows content', async () => {
  const { win, doc, errors } = await load(buildReport(sample, template));
  for (const id of win.WagonmasterWaypoint.tabs) {
    win.WagonmasterWaypoint.show(id);
    const main = doc.querySelector('main');
    assert.ok(main.textContent.length > 40, `tab ${id} has content`);
    assert.doesNotMatch(main.textContent, /could not be drawn/, `tab ${id} drew`);
  }
  assert.deepEqual(errors, []);
});

test('servers table joins assessment data, filters and opens detail', async () => {
  const { win, doc } = await load(buildReport(sample, template));
  win.WagonmasterWaypoint.show('servers');
  const info = () => doc.querySelector('main .info').textContent;
  assert.match(info(), /240 of 240 rows/);
  const search = doc.querySelector('main input[type=search]');
  search.value = 'iic-sql';
  search.dispatchEvent(new win.Event('input'));
  assert.match(info(), /^\d+ of 240 rows$/);
  assert.notEqual(info(), '240 of 240 rows');
  const firstRow = doc.querySelector('main tbody tr');
  assert.match(firstRow.textContent, /iic-sql-/);
  assert.match(firstRow.textContent, /Ready|Not ready|Unknown/);
  firstRow.click();
  const drawer = doc.querySelector('.drawer');
  assert.ok(drawer, 'detail drawer opened');
  assert.match(drawer.textContent, /Full discovery record/);
});

test('data explorer lists every dataset with all fields', async () => {
  const { win, doc } = await load(buildReport(sample, template));
  win.WagonmasterWaypoint.show('explorer');
  const options = [...doc.querySelectorAll('main select[aria-label=Dataset] option')].map((o) => o.value);
  assert.equal(options.length, 32);
  assert.ok(options.includes('Discovery_VMware_Machines'));
  const headers = [...doc.querySelectorAll('main th')].map((th) => th.textContent);
  assert.ok(headers.length > 5);
});

test('field coverage is complete for the core fields on sample data', async () => {
  const { win } = await load(buildReport(sample, template));
  win.WagonmasterWaypoint.show('quality');
  const cov = win.WagonmasterWaypoint.coverage;
  for (const key of ['machine.name', 'machine.osName', 'machine.cores', 'machine.memoryMb', 'assessed.suitability', 'assessed.machineId', 'sqlServer.version', 'migration.state']) {
    assert.ok(cov[key], `${key} was read`);
    assert.equal(cov[key].hit, cov[key].seen, `${key} matched every record`);
  }
});

test('does not execute markup found in data', async () => {
  const html = buildReport(sample, template).replace('"displayName": "iic-', '"displayName": "<img src=x onerror=window.__pwned=1><\\/script><script>window.__pwned=1<\\/script>iic-');
  const { win, doc } = await load(html);
  win.WagonmasterWaypoint.show('servers');
  assert.equal(win.__pwned, undefined);
  assert.equal(doc.querySelectorAll('main img').length, 0);
});

test('an empty export still renders', async () => {
  const html = buildReport(sample, template).replace(/"datasets":\{[\s\S]*\}\}(?=<\/script>)/, '"datasets":{}}');
  const { win, doc, errors } = await load(html);
  assert.deepEqual(errors, []);
  assert.equal(win.WagonmasterWaypoint.machines, 0);
  for (const id of win.WagonmasterWaypoint.tabs) win.WagonmasterWaypoint.show(id);
  assert.doesNotMatch(doc.querySelector('main').textContent, /could not be drawn/);
});

test('Azure sample: Azure Local tab works as a what-if and offers utilization sizing', async () => {
  const { win, doc } = await load(buildReport(sample, template));
  assert.equal(win.WagonmasterWaypoint.azureLocal.target, false);
  win.WagonmasterWaypoint.show('azurelocal');
  const main = doc.querySelector('main');
  assert.match(main.textContent, /Cluster sizing estimate/);
  assert.ok(doc.querySelector('main select[aria-label="Size from"]'), 'utilization basis offered when assessment data exists');
  assert.match(main.textContent, /Not supported/, 'physical servers are flagged');
  const size = win.WagonmasterWaypoint.azureLocal.size(win.WagonmasterWaypoint.azureLocal.defaults);
  assert.equal(size.servers, 220, 'physical servers are left out of sizing');
  assert.ok(size.nodes >= 4);
});

test('Azure Local sample: target detected, migration tracked, estimate recalculates', async () => {
  const { win, doc, errors } = await load(buildReport(sampleAzl, template));
  assert.deepEqual(errors, []);
  const wm = win.WagonmasterWaypoint;
  assert.equal(wm.machines, 180);
  assert.equal(wm.azureLocal.target, true);
  assert.equal(wm.model.migrations, 64);
  assert.match(doc.querySelector('header .meta').textContent, /target Azure Local/);
  assert.match(tileValue(doc, 'Azure Local nodes'), /^\d+$/);
  assert.equal(tileValue(doc, 'Estimated monthly cost'), null, 'no Azure cost tile without an assessment');
  for (const id of wm.tabs) {
    wm.show(id);
    assert.doesNotMatch(doc.querySelector('main').textContent, /could not be drawn/, `tab ${id} drew`);
  }
  wm.show('migration');
  assert.match(doc.querySelector('main').textContent, /iic-azl-clus01/);
  assert.match(doc.querySelector('main').textContent, /Migration completed/);
  wm.show('azurelocal');
  assert.equal(doc.querySelector('main select[aria-label="Size from"]'), null, 'no utilization basis without assessment data');
  const before = tileValue(doc, 'Nodes needed');
  const ratio = doc.querySelector('main input[aria-label="Virtual CPUs per physical core"]');
  ratio.value = '1';
  ratio.dispatchEvent(new win.Event('input'));
  const after = tileValue(doc, 'Nodes needed');
  assert.ok(Number(after) > Number(before), `nodes rise when the CPU ratio drops (${before} -> ${after})`);
  const base = wm.azureLocal.size(wm.azureLocal.defaults);
  const two = wm.azureLocal.size({ ...wm.azureLocal.defaults, resiliency: 'two' });
  assert.ok(two.needRawTb < base.needRawTb, 'two way mirror needs less raw storage');
  for (const key of ['migration.name', 'migration.state', 'migration.targetCluster', 'migration.instanceType']) {
    assert.equal(wm.coverage[key].hit, wm.coverage[key].seen, `${key} matched every record`);
  }
});

function readSample(name) {
  return JSON.parse(readFileSync(join(sample, 'json', name + '.json'), 'utf8').replace(/^﻿/, ''));
}
function optionFor(doc, pattern) {
  const sel = doc.querySelector('main select[aria-label=Assessment]');
  const opt = [...sel.options].find((o) => pattern.test(o.textContent));
  return { sel, opt };
}

test('project level (AssessmentV2) machine assessments are read and labelled', async () => {
  const { win, doc, errors } = await load(buildReport(sample, template));
  assert.deepEqual(errors, []);
  const wm = win.WagonmasterWaypoint;
  assert.equal(wm.model.assessments, 3, 'two group based and one project level');
  const v2Rows = readSample('AssessmentV2_Machine_AssessedMachines').length;
  wm.show('assessments');
  assert.match(doc.querySelector('main select[aria-label=Assessment]').textContent, /group: all-servers/);
  const { sel, opt } = optionFor(doc, /vmware-as-is\s+\(project level, \d+ servers\)/);
  assert.ok(opt, 'project level assessment listed');
  sel.value = opt.value;
  sel.dispatchEvent(new win.Event('change'));
  assert.equal(tileValue(doc, 'Servers assessed'), String(v2Rows));
  assert.match(tileValue(doc, 'Monthly cost'), /^\$[\d,]+$/);
  assert.match(doc.querySelector('main').textContent, /Security and management/);
  const cov = wm.coverage;
  for (const key of ['assessedV2.name', 'assessedV2.machineId', 'assessedV2.suitability', 'assessedV2.total', 'assessmentV2.location']) {
    assert.ok(cov[key], `${key} was read`);
    assert.equal(cov[key].hit, cov[key].seen, `${key} matched every record`);
  }
});

test('reads a list wrapped twice and falls back to the Resource Graph copy of assessed machines', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'waypoint-'));
  try {
    cpSync(sample, dir, { recursive: true });
    const strip = (rec) => Object.fromEntries(Object.entries(rec).filter(([k]) => !k.startsWith('_')));
    const list = readSample('AssessmentV2_Machine');
    writeFileSync(join(dir, 'json', 'AssessmentV2_Machine.json'), JSON.stringify([{ _Project: list[0]._Project, value: list.map(strip) }]));
    const rows = readSample('AssessmentV2_Machine_AssessedMachines').map((r) => ({ _Project: r._Project, ...strip(r) }));
    rmSync(join(dir, 'json', 'AssessmentV2_Machine_AssessedMachines.json'));
    // Resource Graph also returns an assessment project this project does not link to.
    const unrelated = { ...rows[0], id: rows[0].id.replace('/assessmentProjects/iic-migrate-assessment/', '/assessmentProjects/other-team/').replace('/vmware-as-is/', '/other-team-servers/') };
    writeFileSync(join(dir, 'json', 'ResourceGraph_assessmentprojects_assessments_assessedmachines.json'), JSON.stringify([...rows, unrelated]));
    const { win, doc, errors } = await load(buildReport(dir, template));
    assert.deepEqual(errors, []);
    assert.equal(win.WagonmasterWaypoint.model.assessments, 3, 'the wrapped list is unwrapped and the unrelated assessment project is left out');
    win.WagonmasterWaypoint.show('assessments');
    assert.match(doc.querySelector('main').textContent, /read from the Resource Graph copy/);
    const { opt } = optionFor(doc, /vmware-as-is\s+\(project level, (\d+) servers\)/);
    assert.ok(opt, 'rows joined to the assessment by the name in their id');
    assert.match(opt.textContent, new RegExp(`, ${rows.length} servers`));
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test('same-named project level assessments in two assessment projects stay apart', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'waypoint-'));
  try {
    cpSync(sample, dir, { recursive: true });
    const other = (id) => id.replace('/assessmentProjects/iic-migrate-assessment/', '/assessmentProjects/second-project/');
    const list = readSample('AssessmentV2_Machine');
    const twin = { ...list[0], _AssessmentProject: 'second-project', id: other(list[0].id), properties: { ...list[0].properties, settings: { ...list[0].properties.settings, currency: 'EUR' } } };
    writeFileSync(join(dir, 'json', 'AssessmentV2_Machine.json'), JSON.stringify([...list, twin]));
    const rows = readSample('AssessmentV2_Machine_AssessedMachines');
    const twinRow = { ...rows[0], _AssessmentProject: 'second-project', id: other(rows[0].id) };
    writeFileSync(join(dir, 'json', 'AssessmentV2_Machine_AssessedMachines.json'), JSON.stringify([...rows, twinRow]));
    const { win, doc, errors } = await load(buildReport(dir, template));
    assert.deepEqual(errors, []);
    assert.equal(win.WagonmasterWaypoint.model.assessments, 4);
    win.WagonmasterWaypoint.show('assessments');
    const labels = [...doc.querySelector('main select[aria-label=Assessment]').options].map((o) => o.textContent).filter((t) => /vmware-as-is/.test(t));
    assert.equal(labels.length, 2);
    assert.ok(labels.some((t) => new RegExp(`, ${rows.length} servers`).test(t)), 'first keeps its own rows');
    assert.ok(labels.some((t) => /, 1 servers/.test(t)), 'second has only its own row');
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
