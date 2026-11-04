// Captures of the app itself. hot: [x, y, width, height in % of the capture, screen it opens, label]
const back = [1.5, 1, 9, 5.4, 'list', 'Back to all runs'];
export const SCREENS = {
  list: { src: 'img/panel-list.webp', alt: 'BuildBeacon’s panel. The heading says ledger needs you. Below it, runs are grouped by project: ledger waiting on an edit approval, atlas-api failed, field-data running and storefront succeeded.',
    hot: [[3, 22, 94, 8.6, 'input', 'Open the ledger agent session'], [3, 43, 94, 8.6, 'failed', 'Open the failed atlas-api run'], [3, 64, 94, 8.6, 'running', 'Open the running field-data script']] },
  failed: { src: 'img/panel-failed.webp', alt: 'The record of a failed npm test: exited 1, the five lines that matter including 2163 !== 2164, links to invoice.test.js lines 16 and 18, and a timeline.', hot: [back, [16.5, 20.5, 12.5, 4, 'log', 'Show its log']] },
  log: { src: 'img/panel-log.webp', alt: 'The log of the same run with a search for 2163, showing match 1 of 2 highlighted.', hot: [back, [4, 20.5, 12.5, 4, 'failed', 'Show its record']] },
  input: { src: 'img/panel-input.webp', alt: 'A Claude Code session: approval requested to edit totals.csv. The timeline is hatched amber from the moment it asked until now.', hot: [back] },
  running: { src: 'img/panel-running.webp', alt: 'A running Python script with its elapsed time, a Show Terminal Tab button and a Stop button.', hot: [back] },
};
export const COMPARE = {
  rows: [
    ['Main job', 'Tell you something happened in a terminal', 'Show what coding agents are doing', 'Keep a record of each run'],
    ['What it covers', 'Commands. Some terminals also report agent status', 'Usually coding agents, often many of them', 'Commands you start with it, plus Claude Code and Codex'],
    ['What you can check later', 'Varies, from a single alert to command history with exit status', 'Usually session status or conversation history', 'Command, folder, result, printed errors, searchable log and timeline'],
    ['Needs your input', 'Varies by terminal', 'Usually hooks or logs. Some let you answer in place', 'Shown when the agent’s own hook reports it. You answer in the agent'],
    ['Getting back', 'Often the terminal’s own tab', 'Commonly jumps to the session', 'Terminal or iTerm2 tab, file and line, folder, or a resume command'],
  ],
  note: 'Based on product pages and documentation read on 25 December 2026. Products differ within each group. Several agent monitors support more agents than BuildBeacon and let you approve from their own window. If that is what you need, they are the better pick.',
};
export const BUILD = { size: 'The download is 3.3 MB.', sha: 'SHA-256 66b3c3f0e36f39bbf7d5d457a209daf42c05c7322312127b57239f59a9dc9e36', film: 'Twenty-two seconds of the real app, recorded in one take. It opens a failed test, finds the wrong number in its log, then stops a script that is still running. The circles mark each click.' };
