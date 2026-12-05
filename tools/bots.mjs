#!/usr/bin/env node
// Bot-Spieler für Roundtable: legen Konten an, gehen in die PLAY-Warteschlange (oder treten
// per Code bei) und spielen die Partie: Vorschlag einreichen, abstimmen, manchmal forken.
//
//   node tools/bots.mjs --url http://127.0.0.1:54321 --key <publishable> --service <secret> --count 2
//   node tools/bots.mjs ... --code ABC123        # einem eigenen Table per Code beitreten
//   node tools/bots.mjs ... --rounds 2           # nach 2 Runden nichts mehr vorschlagen
//   node tools/bots.mjs ... --cleanup            # alle Bot-Konten (…@bots.roundtable.test) löschen
//
// Der Service-Key wird nur zum Anlegen bereits bestätigter Konten gebraucht und bleibt lokal.

import { createClient } from '@supabase/supabase-js';

const args = Object.fromEntries(
  process.argv.slice(2).reduce((acc, a, i, all) => {
    if (a.startsWith('--')) acc.push([a.slice(2), all[i + 1]?.startsWith('--') || all[i + 1] === undefined ? true : all[i + 1]]);
    return acc;
  }, []),
);
const url = args.url ?? process.env.SUPABASE_URL;
const key = args.key ?? process.env.SUPABASE_ANON_KEY;
const service = args.service ?? process.env.SUPABASE_SERVICE_KEY;
const count = Number(args.count ?? 2);
const maxRounds = Number(args.rounds ?? 3);
const DOMAIN = 'bots.roundtable.test';

if (!url || !key || !service) {
  console.error('Need --url, --key and --service (or SUPABASE_URL / SUPABASE_ANON_KEY / SUPABASE_SERVICE_KEY).');
  process.exit(1);
}

const admin = createClient(url, service, { auth: { persistSession: false, autoRefreshToken: false } });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const pick = (xs) => xs[Math.floor(Math.random() * xs.length)];

const NAMES = ['diogenes', 'hypatia', 'zeno', 'epictetus', 'seneca', 'anaxagoras', 'parmenides', 'heraclitus', 'boethius', 'avicenna'];
const THOUGHTS = [
  'Before we answer, we should agree on what the key word in the question means.',
  'Our intuitions here may be shaped more by habit than by reason.',
  'Perhaps both sides are right about different things, and the conflict is only apparent.',
  'Consider the extreme case: if the claim fails there, it fails in general.',
  'What would change in practice if we accepted this? That tells us what is at stake.',
  'We keep assuming a single answer; maybe the question has several layers.',
  'The burden of proof lies with whoever claims something beyond ordinary experience.',
  'A good answer should explain why so many people believe the opposite.',
  'Let us separate what is true from what is useful to believe.',
  'The previous step is right, but it leaves out the perspective of those affected.',
];

if (args.cleanup) {
  const { data } = await admin.auth.admin.listUsers({ perPage: 1000 });
  const bots = data.users.filter((u) => u.email?.endsWith('@' + DOMAIN));
  for (const u of bots) await admin.auth.admin.deleteUser(u.id);
  console.log(`Deleted ${bots.length} bot accounts.`);
  process.exit(0);
}

async function makeBot(i) {
  const tag = Math.random().toString(36).slice(2, 6);
  const username = `${NAMES[i % NAMES.length]}_${tag}`.slice(0, 20);
  const email = `${username}@${DOMAIN}`;
  const password = `bot-${tag}-${Date.now()}`;
  const { error } = await admin.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    user_metadata: { username, terms_accepted: true },
  });
  if (error) throw error;
  const client = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data, error: e2 } = await client.auth.signInWithPassword({ email, password });
  if (e2) throw e2;
  return { name: username, id: data.user.id, sb: client, log: (...m) => console.log(`[${username}]`, ...m) };
}

async function rpc(bot, fn, params) {
  const { data, error } = await bot.sb.rpc(fn, params);
  if (error) throw new Error(`${fn}: ${error.message}`);
  return data;
}

async function findBranch(bot) {
  if (args.code) return rpc(bot, 'join_table', { p_code: String(args.code) });
  const t0 = Date.now();
  await rpc(bot, 'enqueue');
  bot.log('queued');
  for (;;) {
    try {
      const r = await rpc(bot, 'queue_ping');
      if (r.matched_branch_id) {
        // QS-1 (Zeitverhalten): Zeit von PLAY bis "MATCH FOUND", wie sie der Spieler erlebt.
        bot.log(`matched after ${((Date.now() - t0) / 1000).toFixed(1)} s`);
        return r.matched_branch_id;
      }
      if (!r.queued) await rpc(bot, 'enqueue');
    } catch (e) {
      bot.log('retrying:', e.message);
    }
    await sleep(3000);
  }
}

async function play(bot) {
  let branchId = await findBranch(bot);
  bot.log('playing in branch', branchId);
  const done = new Set(); // "phase:round", in denen der Bot schon gehandelt hat
  let round = 0;

  for (;;) {
    await sleep(2000 + Math.random() * 2000);
    const { data: b, error: be } = await bot.sb.from('branches').select('*').eq('id', branchId).maybeSingle();
    if (be) continue; // Netzwerk- oder Serverfehler: nächster Durchlauf
    if (!b) return bot.log('branch gone');

    // Nach einem Fork sitzt der Bot evtl. in einem neuen Branch desselben Tables.
    const { data: member } = await bot.sb.from('branch_members').select('branch_id').eq('branch_id', branchId).eq('user_id', bot.id);
    if (!member?.length) {
      const { data: mine } = await bot.sb.from('branch_members').select('branch_id, branches!inner(table_id, phase)').eq('user_id', bot.id).eq('branches.table_id', b.table_id);
      const next = mine?.find((m) => m.branches.phase !== 'closed');
      if (!next) return bot.log('left the table');
      branchId = next.branch_id;
      bot.log('followed a fork into', branchId);
      continue;
    }

    if (b.phase_ends_at && new Date(b.phase_ends_at) < new Date()) await rpc(bot, 'advance_branch', { p_branch: branchId }).catch(() => {});
    const step = `${b.phase}:${b.round}`;
    if (done.has(step)) continue;

    try {
      if (b.phase === 'closed') return bot.log('table closed');
      if (b.phase === 'suggesting') {
        round = b.round;
        if (round > maxRounds) {
          done.add(step);
          bot.log(`round ${round}: staying silent`);
          continue;
        }
        await rpc(bot, 'submit_block', { p_branch: branchId, p_body: pick(THOUGHTS) });
        bot.log(`round ${b.round}: proposed`);
      } else if (b.phase === 'voting') {
        const { data: blocks } = await bot.sb.from('blocks').select('id, author_id, is_none').eq('branch_id', branchId).eq('round', b.round).eq('status', 'proposed');
        const options = (blocks ?? []).filter((x) => x.author_id !== bot.id);
        const real = options.filter((x) => !x.is_none);
        const choice = real.length && Math.random() < 0.85 ? pick(real) : pick(options);
        if (choice) {
          await rpc(bot, 'cast_vote', { p_branch: branchId, p_block: choice.id });
          bot.log(`round ${b.round}: voted${choice.is_none ? ' "none of these"' : ''}`);
        }
      } else if (b.phase === 'forking') {
        const { data: v } = await bot.sb.from('votes').select('block_id').eq('branch_id', branchId).eq('round', b.round);
        const { data: blk } = v?.length ? await bot.sb.from('blocks').select('status, is_none').eq('id', v[0].block_id).single() : { data: null };
        if (blk?.status === 'proposed' && !blk.is_none && Math.random() < 0.3) {
          await rpc(bot, 'join_fork', { p_branch: branchId, p_block: v[0].block_id });
          bot.log(`round ${b.round}: following a fork`);
        }
      }
      done.add(step);
    } catch (e) {
      // z. B. "you can act from the next phase": beim nächsten Durchlauf erneut versuchen.
      if (!/next phase|not in/.test(e.message)) bot.log('error', e.message);
    }
  }
}

const bots = [];
for (let i = 0; i < count; i++) bots.push(await makeBot(i));
console.log(`Started ${bots.length} bots: ${bots.map((b) => b.name).join(', ')}`);
await Promise.all(bots.map((b) => play(b).catch((e) => b.log('stopped:', e.message))));
console.log('All bots finished. Remove them later with --cleanup.');
