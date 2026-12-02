// One item as JSON: its own fields, everything linked to it as references (itemType, key and
// name, so the file has no cycles and stays small), and the full raw record from the export.
import { ITEM_TYPE_IDS, ITEM_TYPES, type ItemType } from '../model/registry';
import type { Base, Model } from '../model/types';

// itemType is the kind of item (server, web-app, …). It is separate from an item's own
// fields, some of which are called type (a web app's IIS or Tomcat, for example).
interface Ref { itemType?: ItemType; key: string; name: string; dataset: string }

function isBase(v: unknown): v is Base {
  return !!v && typeof v === 'object' && 'key' in v && 'dataset' in v && 'record' in v;
}

/** Item type of every entity in the model, for references. */
export function typeIndex(model: Model): Map<Base, ItemType> {
  const m = new Map<Base, ItemType>();
  for (const t of ITEM_TYPE_IDS) for (const x of ITEM_TYPES[t].list(model) as Base[]) m.set(x, t);
  return m;
}

function ref(x: Base, types: Map<Base, ItemType>): Ref {
  return { itemType: types.get(x), key: x.key, name: x.name, dataset: x.dataset };
}

/** Plain values pass through; linked items become references; nested objects one level deep are cleaned the same way. */
function clean(v: unknown, types: Map<Base, ItemType>, depth: number): unknown {
  if (isBase(v)) return ref(v, types);
  if (Array.isArray(v)) return v.map((x) => clean(x, types, depth));
  if (v && typeof v === 'object' && depth < 2) {
    return Object.fromEntries(Object.entries(v as Record<string, unknown>).map(([k, x]) => [k, clean(x, types, depth + 1)]));
  }
  return v;
}

export function itemToJson(type: ItemType, item: Base, model: Model): Record<string, unknown> {
  const types = typeIndex(model);
  const out: Record<string, unknown> = { itemType: type, exportedBy: 'Wagonmaster Waypoint' };
  for (const [k, v] of Object.entries(item)) {
    if (k === 'record') continue;
    out[k] = clean(v, types, 0);
  }
  out.record = item.record;
  return out;
}
