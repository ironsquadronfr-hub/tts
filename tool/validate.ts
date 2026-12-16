import { exec, exit } from 'shelljs';

/**
 * Executes a tool on the command-line.
 *
 * @param name
 * @param args
 */
function runTool(name: string, ...args: string[]): void {
  console.log(`\nEXEC: ${name}`);
  console.log(...args);
  const result = exec(`${name} ${args.join(' ')}`);
  if (result.code !== 0) {
    console.error(`FAIL: ${name}`, args);
    exit(1);
  } else {
    console.log(`DONE: ${name}`);
  }
}

// Validate that the contrib files are valid, each kind against its schema.
const ajv = process.platform === 'win32' ? 'ajv.cmd' : 'ajv';
for (const [data, schema] of [
  // homebrew.json and official.json
  ['./contrib/cards/*.json', 'CardSet'],
  // [...]Units.json files: a set of Ranks containing units
  ['./contrib/cards/**/*Units.json', 'UnitSet'],
  // [...]Unit.json files: a single unit
  ['./contrib/cards/**/*Unit.json', 'Unit'],
]) {
  runTool(
    ajv,
    `-d "${data}"`,
    `-s "./mod/schema/${schema}.json"`,
    '-r "./mod/schema/deps/**.json"',
    '--strict',
    '--errors=line',
    '--changes=line',
  );
}
