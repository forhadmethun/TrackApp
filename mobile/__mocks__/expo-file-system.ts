import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const join = (parts: (string | { uri: string })[]) => path.join(...parts.map((part) => (typeof part === 'string' ? part : part.uri)));

export class File {
  uri: string;
  constructor(...parts: (string | { uri: string })[]) { this.uri = join(parts); }
  get name() { return path.basename(this.uri); }
  get exists() { return fs.existsSync(this.uri); }
  textSync() { return fs.readFileSync(this.uri, 'utf8'); }
  write(text: string) { fs.writeFileSync(this.uri, text); }
}

export class Directory {
  uri: string;
  constructor(...parts: (string | { uri: string })[]) { this.uri = join(parts); }
  get name() { return path.basename(this.uri); }
  get exists() { return fs.existsSync(this.uri); }
  create() { fs.mkdirSync(this.uri, { recursive: true }); }
  delete() { fs.rmSync(this.uri, { recursive: true }); }
  list() {
    return fs.readdirSync(this.uri, { withFileTypes: true }).map((entry) => new (entry.isDirectory() ? Directory : File)(this, entry.name));
  }
}

// On `globalThis`, so a relaunch in a test finds the same folder.
const shared = globalThis as unknown as { documents?: string };
shared.documents ??= fs.mkdtempSync(path.join(os.tmpdir(), 'trackapp-'));
export const Paths = { document: new Directory(shared.documents) };
