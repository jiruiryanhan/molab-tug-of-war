const BASE = 'http://127.0.0.1:9077';
const NS = 'demo-tug-default-rtdb';
const H = 'hostuid', P = 'playeruid', Q = 'thirduid';

// The emulator applies `auth_variable_override` only to a request that carries admin
// credentials -- the Admin SDK's databaseAuthVariableOverride semantics: authenticate as
// owner, then be evaluated against the rules as that uid (or as nobody, with `null`).
function url(path, uid) {
  const override = uid ? JSON.stringify({ uid }) : 'null';
  return `${BASE}/${path}.json?ns=${NS}&auth_variable_override=${encodeURIComponent(override)}`;
}
async function req(method, path, uid, body) {
  const o = { method, headers: { Authorization: 'Bearer owner' } };
  if (body !== undefined) { o.body = JSON.stringify(body); o.headers['Content-Type'] = 'application/json'; }
  const r = await fetch(url(path, uid), o);
  return r.status;
}
async function admin(method, path, body) {
  const o = { method, headers: { Authorization: 'Bearer owner' } };
  if (body !== undefined) { o.body = JSON.stringify(body); o.headers['Content-Type'] = 'application/json'; }
  const r = await fetch(`${BASE}/${path}.json?ns=${NS}`, o);
  if (r.status >= 300) throw new Error(`seed failed ${path}: ${r.status} ${await r.text()}`);
}

const rec = (id, team = 'red', slot = -1) => ({ id, name: 'Name ' + id, team, slot, joinedAt: 1000 });
const ST = { x: 0, vx: 0, seq: 0, elapsed: 0, t: 0 };
const META = (hostId = H) => ({ code: 'ABCD', hostId, status: 'lobby', createdAt: 1000, round: 0 });

async function seed({ hostId = H, players = [H, P] } = {}) {
  await admin('DELETE', 'tug');
  const room = { meta: META(hostId), state: ST, players: {}, inputs: {} };
  for (const id of players) { room.players[id] = rec(id); room.inputs[id] = { tugs: 0, t: 1000 }; }
  await admin('PUT', 'tug/rooms/ABCD', room);
}

let pass = 0, fail = 0;
const failures = [];
async function check(expect, label, method, path, uid, body) {
  const s = await req(method, path, uid, body);
  const allowed = s >= 200 && s < 300;
  const ok = (expect === 'ALLOW') === allowed;
  if (ok) pass++; else { fail++; failures.push(`[want ${expect}] ${label} -> HTTP ${s}`); }
  console.log(`${ok ? 'pass' : 'FAIL'}  ${expect.padEnd(5)}  ${label.padEnd(58)} HTTP ${s}`);
}
function group(n) { console.log(`\n--- ${n} ---`); }

// ---------------------------------------------------------------- enforcement canary
group('enforcement canary (these MUST behave, or rules are being bypassed)');
await admin('DELETE', 'tug');
await check('DENY', 'write to /tug/garbage (no rule covers it)', 'PUT', 'tug/garbage', P, { a: 1 });
await check('DENY', 'unauthenticated write to a room', 'PUT', 'tug/rooms/ABCD/meta/status', null, 'lobby');

// ---------------------------------------------------------------- creating a room
group('creating a room');
await admin('DELETE', 'tug');
await check('ALLOW', 'host creates a room naming itself host', 'PUT', 'tug/rooms/ABCD', H, { meta: META(H), state: ST });
await admin('DELETE', 'tug');
await check('DENY', 'creating a room that names someone else host', 'PUT', 'tug/rooms/ABCD', P, { meta: META(H), state: ST });
await admin('DELETE', 'tug');
await check('DENY', 'unauthenticated room creation', 'PUT', 'tug/rooms/ABCD', null, { meta: META(H), state: ST });
await seed();
await check('DENY', 'host overwrites a room that already exists', 'PUT', 'tug/rooms/ABCD', H, { meta: META(H), state: ST });
await seed();
await check('DENY', 'meta/code must match the room key', 'PUT', 'tug/rooms/ABCD/meta/code', H, 'ZZZZ');
await check('DENY', 'junk key under meta', 'PUT', 'tug/rooms/ABCD/meta/nonsense', H, 1);

// ---------------------------------------------------------------- player records
group('player records');
await seed();
await check('ALLOW', 'you write your own record', 'PUT', 'tug/rooms/ABCD/players/' + P, P, rec(P));
await check('DENY', "you write somebody else's record", 'PUT', 'tug/rooms/ABCD/players/' + H, P, rec(H));
await check('DENY', 'record whose id does not match its key', 'PUT', 'tug/rooms/ABCD/players/' + P, P, rec(H));
await check('DENY', 'record with an extra key', 'PUT', 'tug/rooms/ABCD/players/' + P, P, { ...rec(P), cheat: 1 });
await check('DENY', 'empty name', 'PUT', 'tug/rooms/ABCD/players/' + P, P, { ...rec(P), name: '' });
await check('DENY', 'bogus team', 'PUT', 'tug/rooms/ABCD/players/' + P, P, { ...rec(P), team: 'green' });
await check('ALLOW', 'you switch your own team', 'PUT', 'tug/rooms/ABCD/players/' + P + '/team', P, 'blue');
await check('ALLOW', 'host sets your team (shuffle / seating)', 'PUT', 'tug/rooms/ABCD/players/' + P + '/team', H, 'red');
await check('ALLOW', 'host sets your slot', 'PUT', 'tug/rooms/ABCD/players/' + P + '/slot', H, 0);
await check('DENY', "non-host sets another player's slot", 'PUT', 'tug/rooms/ABCD/players/' + H + '/slot', P, 0);
await check('DENY', 'slot that is not a number', 'PUT', 'tug/rooms/ABCD/players/' + P + '/slot', P, 'x');
await check('ALLOW', 'a normal-sized avatar (20k chars)', 'PUT', 'tug/rooms/ABCD/players/' + P + '/photo', P, 'a'.repeat(20000));
await check('DENY', 'an oversized avatar (50k chars)', 'PUT', 'tug/rooms/ABCD/players/' + P + '/photo', P, 'a'.repeat(50000));
await check('ALLOW', 'you remove your own record (leave)', 'DELETE', 'tug/rooms/ABCD/players/' + P, P);
await seed();
await check('DENY', "you remove somebody else's record", 'DELETE', 'tug/rooms/ABCD/players/' + H, P);

// ---------------------------------------------------------------- inputs: the tug counts
group('inputs (the tug counts)');
await seed();
await check('ALLOW', 'you write your own tug count', 'PUT', 'tug/rooms/ABCD/inputs/' + P, P, { tugs: 3, t: 1001 });
await check('DENY', "you write somebody else's tug count", 'PUT', 'tug/rooms/ABCD/inputs/' + H, P, { tugs: 999, t: 1001 });
await check('ALLOW', "host zeroes a player's count at round start", 'PUT', 'tug/rooms/ABCD/inputs/' + P, H, { tugs: 0, t: 1001 });
await check('DENY', 'negative tug count', 'PUT', 'tug/rooms/ABCD/inputs/' + P, P, { tugs: -1, t: 1001 });
await check('DENY', 'input with an extra key', 'PUT', 'tug/rooms/ABCD/inputs/' + P, P, { tugs: 1, t: 1, x: 1 });
await check('ALLOW', 'you remove your own input', 'DELETE', 'tug/rooms/ABCD/inputs/' + P, P);

// ---------------------------------------------------------------- the simulation
group('the rope (state) and meta');
await seed();
await check('ALLOW', 'host publishes the rope', 'PUT', 'tug/rooms/ABCD/state', H, { x: 5, vx: 2, seq: 7, elapsed: 1, t: 1001 });
await check('DENY', 'a player publishes the rope', 'PUT', 'tug/rooms/ABCD/state', P, { x: 250, vx: 0, seq: 99, elapsed: 1, t: 1001 });
await check('DENY', 'rope position that is not a number', 'PUT', 'tug/rooms/ABCD/state/x', H, 'nope');
await check('ALLOW', 'host moves the room to countdown', 'PUT', 'tug/rooms/ABCD/meta/status', H, 'countdown');
await check('DENY', 'a player changes the status', 'PUT', 'tug/rooms/ABCD/meta/status', P, 'finished');
await check('DENY', 'bogus status', 'PUT', 'tug/rooms/ABCD/meta/status', H, 'whatever');
await check('ALLOW', 'host sets the winner', 'PUT', 'tug/rooms/ABCD/meta/winner', H, 'red');
await check('ALLOW', 'host clears the winner (null)', 'DELETE', 'tug/rooms/ABCD/meta/winner', H);
await check('ALLOW', 'host sets startAt', 'PUT', 'tug/rooms/ABCD/meta/startAt', H, 1500);
await check('ALLOW', 'host clears startAt (null)', 'DELETE', 'tug/rooms/ABCD/meta/startAt', H);
await check('ALLOW', 'host bumps the round', 'PUT', 'tug/rooms/ABCD/meta/round', H, 1);

// ---------------------------------------------------------------- the real multi-path writes
group('multi-path writes exactly as the app sends them');
const startRound = {
  [`rooms/ABCD/players/${H}/team`]: 'red',
  [`rooms/ABCD/players/${H}/slot`]: 0,
  [`rooms/ABCD/players/${P}/team`]: 'blue',
  [`rooms/ABCD/players/${P}/slot`]: 0,
  [`rooms/ABCD/inputs/${H}`]: { tugs: 0, t: 1001 },
  [`rooms/ABCD/inputs/${P}`]: { tugs: 0, t: 1001 },
  'rooms/ABCD/meta/status': 'countdown',
  'rooms/ABCD/meta/startAt': 4500,
  'rooms/ABCD/meta/round': 1,
  'rooms/ABCD/meta/winner': null,
  'rooms/ABCD/state': ST,
};
await seed();
await check('ALLOW', 'host startRound() multi-path update', 'PATCH', 'tug', H, startRound);
await seed();
await check('DENY', 'a player sends the same startRound update', 'PATCH', 'tug', P, startRound);
await seed();
await check('ALLOW', 'host leave() hands off and removes itself', 'PATCH', 'tug', H, {
  'rooms/ABCD/meta/hostId': P,
  [`rooms/ABCD/players/${H}`]: null,
  [`rooms/ABCD/inputs/${H}`]: null,
});
await seed();
await check('ALLOW', 'host backToLobby() multi-path update', 'PATCH', 'tug', H, {
  'rooms/ABCD/meta/status': 'lobby',
  'rooms/ABCD/meta/winner': null,
  'rooms/ABCD/meta/startAt': null,
  'rooms/ABCD/state': ST,
  [`rooms/ABCD/players/${H}/slot`]: -1,
  [`rooms/ABCD/players/${P}/slot`]: -1,
});
await seed();
await check('ALLOW', 'host finishRound() multi-path update', 'PATCH', 'tug', H, {
  'rooms/ABCD/meta/status': 'finished',
  'rooms/ABCD/meta/winner': 'blue',
  'rooms/ABCD/state': { x: 250, vx: 0, seq: 12, elapsed: 9, t: 1002 },
});

// ---------------------------------------------------------------- host migration
group('host migration');
await seed({ hostId: H, players: [P] });              // the host's record is gone
await check('ALLOW', 'longest-present player claims a vacated room', 'PUT', 'tug/rooms/ABCD/meta/hostId', P, P);
await seed({ hostId: '', players: [P] });             // onDisconnect cleared hostId
await check('ALLOW', 'player claims a room whose hostId was cleared', 'PUT', 'tug/rooms/ABCD/meta/hostId', P, P);
await seed({ hostId: H, players: [H, P] });           // the host is still here
await check('DENY', 'player grabs the room while the host is present', 'PUT', 'tug/rooms/ABCD/meta/hostId', P, P);
await seed({ hostId: H, players: [P] });
await check('DENY', 'player hands the vacated room to a third party', 'PUT', 'tug/rooms/ABCD/meta/hostId', P, Q);
await seed({ hostId: H, players: [H, P] });
await check('ALLOW', 'host clears hostId (its own onDisconnect)', 'PUT', 'tug/rooms/ABCD/meta/hostId', H, '');

// ---------------------------------------------------------------- tearing the room down
group('tearing the room down');
await seed();
await check('ALLOW', 'host deletes the room (last one out)', 'DELETE', 'tug/rooms/ABCD', H);
await seed();
await check('DENY', 'a player deletes the room', 'DELETE', 'tug/rooms/ABCD', P);

// ---------------------------------------------------------------- reading
group('reading');
await seed();
await check('ALLOW', 'signed-in phone reads a room (needed to join)', 'GET', 'tug/rooms/ABCD', P);
await check('DENY', 'unauthenticated read', 'GET', 'tug/rooms/ABCD', null);

console.log(`\n================  ${pass} passed, ${fail} failed  ================`);
if (fail) { console.log('\nFailures:'); failures.forEach(f => console.log('  ' + f)); process.exit(1); }
