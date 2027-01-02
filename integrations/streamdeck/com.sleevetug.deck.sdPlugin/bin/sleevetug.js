// Talks to the Sleevetug app's deck on this Mac: finds it through deck.json and keeps a live copy of its state.
import { readFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join } from 'node:path';

const home = process.env.SLEEVETUG_HOME || join(homedir(), 'Library/Application Support/Sleevetug');

export class Sleevetug {
  /** null while the app, or its deck, is not there. */
  state = null;
  received = 0;

  constructor(onChange) { this.onChange = onChange; }

  async run() {
    let wait = 500;
    for (;;) {
      try { await this.listen(); wait = 500; } catch { /* not there yet */ }
      this.set(null);
      await new Promise((done) => { this.wake = done; setTimeout(done, wait); });
      wait = Math.min(wait * 2, 5000);
    }
  }

  /** Drop the connection and try again at once, for example after sleep. */
  reconnect() { this.abort?.abort(); this.wake?.(); }

  // The port and token change on every app start, so they are read each time.
  async access() {
    const { port, token, pid } = JSON.parse(await readFile(join(home, 'deck.json'), 'utf8'));
    process.kill(pid, 0); // a stale file must not send the token to whoever has the port now
    if (!Number.isInteger(port) || typeof token !== 'string') throw new Error('bad deck.json');
    return { url: `http://127.0.0.1:${port}`, headers: { Authorization: `Bearer ${token}` } };
  }

  async listen() {
    const { url, headers } = await this.access();
    this.abort = new AbortController();
    let quiet;
    const alive = () => { clearTimeout(quiet); quiet = setTimeout(() => this.abort.abort(), 40_000); };
    alive();
    try {
      const response = await fetch(`${url}/api/events`, { headers, signal: this.abort.signal });
      if (!response.ok) throw new Error(`events ${response.status}`);
      const decoder = new TextDecoder();
      let buffer = '';
      for await (const chunk of response.body) {
        alive();
        buffer += decoder.decode(chunk, { stream: true });
        let end;
        while ((end = buffer.indexOf('\n\n')) >= 0) {
          const event = buffer.slice(0, end);
          buffer = buffer.slice(end + 2);
          if (event.startsWith('data: ')) this.set(JSON.parse(event.slice(6)));
        }
      }
    } finally {
      clearTimeout(quiet);
    }
  }

  set(state) {
    if (!state && !this.state) return;
    this.state = state;
    this.received = Date.now();
    this.onChange();
  }

  async act(action, id, confirm) {
    try {
      const { url, headers } = await this.access();
      const response = await fetch(`${url}/api/action`, {
        method: 'POST',
        headers: { ...headers, 'Content-Type': 'application/json' },
        body: JSON.stringify({ action, id, confirm }),
        signal: AbortSignal.timeout(5000),
      });
      return await response.json();
    } catch {
      return { ok: false, message: 'Sleevetug is not reachable' };
    }
  }
}
