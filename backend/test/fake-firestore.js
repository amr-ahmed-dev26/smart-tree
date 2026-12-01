// In-memory Firestore for tests: only the parts the server uses.
// Not a full emulator. Listeners fire after every committed write.

export class Timestamp {
  constructor(ms) { this._ms = ms; }
  static fromDate(d) { return new Timestamp(d.getTime()); }
  static now() { return new Timestamp(Date.now()); }
  toMillis() { return this._ms; }
  toDate() { return new Date(this._ms); }
}

class Increment { constructor(n) { this.n = n; } }
class ServerTime {}
export const FieldValue = { increment: (n) => new Increment(n), serverTimestamp: () => new ServerTime() };

const clone = (v) => {
  if (v instanceof Timestamp) return new Timestamp(v._ms);
  if (Array.isArray(v)) return v.map(clone);
  if (v && typeof v === 'object') return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, clone(x)]));
  return v;
};
const val = (v) => (v instanceof Timestamp ? v._ms : v);
const cmp = (a, b) => (val(a) === val(b) ? 0 : val(a) < val(b) ? -1 : 1);

class Snap {
  constructor(ref, data) { this.ref = ref; this.id = ref.id; this._d = data; this.exists = data !== undefined; }
  data() { return this._d === undefined ? undefined : clone(this._d); }
  get(f) { return this._d === undefined ? undefined : clone(this._d[f]); }
}

let auto = 0;

class DocRef {
  constructor(db, c, id) { Object.assign(this, { _db: db, _c: c, id, path: `${c}/${id}` }); }
  async get() { this._db.reads++; return new Snap(this, this._db._col(this._c).get(this.id)); }
  async set(d, o) { this._db._set(this, d, o); this._db._fire(this._c); }
  async update(d) { this._db._update(this, d); this._db._fire(this._c); }
  async create(d) {
    if (this._db._col(this._c).has(this.id)) throw Object.assign(new Error('6 ALREADY_EXISTS: Document already exists'), { code: 6 });
    return this.set(d);
  }
}

class Query {
  constructor(db, c, f = [], lim = null) { Object.assign(this, { _db: db, _c: c, _f: f, _lim: lim }); }
  where(field, op, v) { return new Query(this._db, this._c, [...this._f, [field, op, v]], this._lim); }
  limit(n) { return new Query(this._db, this._c, this._f, n); }
  _run() {
    let rows = [...this._db._col(this._c).entries()];
    for (const [f, op, v] of this._f) {
      rows = rows.filter(([, d]) => {
        if (op === '==') return d[f] !== undefined && cmp(d[f], v) === 0;
        if (op === 'in') return v.some((x) => cmp(d[f], x) === 0);
        throw new Error(`op ${op}`);
      });
    }
    if (this._lim != null) rows = rows.slice(0, this._lim);
    const docs = rows.map(([id, d]) => new Snap(new DocRef(this._db, this._c, id), d));
    return { docs, empty: !docs.length, size: docs.length };
  }
  async get() { this._db.reads += Math.max(1, this._run().size); return this._run(); }
  onSnapshot(next) {
    const listener = () => next(this._run());
    this._db._listeners.push({ c: this._c, listener });
    listener();
    return () => { this._db._listeners = this._db._listeners.filter((l) => l.listener !== listener); };
  }
}

class ColRef extends Query {
  constructor(db, c) { super(db, c); this.id = c; }
  doc(id) { return new DocRef(this._db, this._c, id ?? `auto${++auto}`); }
  async add(d) { const r = this.doc(); await r.set(d); return r; }
}

export class FakeFirestore {
  constructor(now = () => new Date()) { this._data = new Map(); this._listeners = []; this.writes = 0; this.reads = 0; this.now = now; }
  _col(c) { if (!this._data.has(c)) this._data.set(c, new Map()); return this._data.get(c); }
  collection(c) { return new ColRef(this, c); }
  _resolve(prev, d) {
    const out = { ...(prev || {}) };
    for (const [k, v] of Object.entries(d)) {
      out[k] = v instanceof Increment ? (Number(out[k]) || 0) + v.n : v instanceof ServerTime ? Timestamp.fromDate(this.now()) : clone(v);
    }
    return out;
  }
  _set(ref, d, o) { this.writes++; ref._db._col(ref._c).set(ref.id, this._resolve(o?.merge ? this._col(ref._c).get(ref.id) : undefined, d)); }
  _update(ref, d) {
    const store = this._col(ref._c);
    if (!store.has(ref.id)) { const e = new Error(`NOT_FOUND: ${ref.path}`); e.code = 5; throw e; }
    this.writes++;
    store.set(ref.id, this._resolve(store.get(ref.id), d));
  }
  _fire(c) { for (const l of this._listeners) if (l.c === c) l.listener(); }
  batch() {
    const ops = [];
    return {
      set: (r, d, o) => ops.push(() => this._set(r, d, o)),
      update: (r, d) => ops.push(() => this._update(r, d)),
      commit: async () => { const cs = new Set(); for (const op of ops) op(); for (const c of this._data.keys()) cs.add(c); cs.forEach((c) => this._fire(c)); },
    };
  }
  async runTransaction(fn) {
    let wrote = false;
    const ops = [];
    const tx = {
      get: async (r) => { if (wrote) throw new Error('Firestore transactions require all reads before writes.'); return r.get(); },
      set: (r, d, o) => { wrote = true; ops.push([r._c, () => this._set(r, d, o)]); },
      update: (r, d) => { wrote = true; ops.push([r._c, () => this._update(r, d)]); },
    };
    const result = await fn(tx);
    for (const [, op] of ops) op();
    for (const c of new Set(ops.map(([c]) => c))) this._fire(c);
    return result;
  }
  doc(path) { const [c, id] = path.split('/'); return this.collection(c).doc(id); }
  data(path) { const [c, id] = path.split('/'); return this._col(c).get(id); }
}
