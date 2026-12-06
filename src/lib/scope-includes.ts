import { ObjectState, SaveState } from '@matanlurey/tts-save-files';

/**
 * Wraps every `#include` of a compiled script, nested ones too, in its own
 * `do ... end` block.
 *
 * Why: the expander pastes each included file inline, one after the other,
 * so the file-level locals of every include pile up in the script's main
 * chunk. Standard Lua caps a function at 200 active locals; the brain sat
 * at 198 (measured with luac on beta-2026-11-14) although no file reads
 * another file's locals. Inside a `do ... end` a file's locals are released
 * at its `end`, and the global functions it defines keep reaching them as
 * upvalues, so behaviour is unchanged and each file gets the full 200.
 * TTS (MoonSharp) does not enforce the cap itself; luac, used by our checks,
 * does.
 *
 * The one thing this could break: a file reading a local declared by an
 * earlier file. That read would silently turn into a global read (nil).
 * tool/check_include_scopes.py fails the build if any such read exists.
 *
 * The added lines sit between the two `----#include` markers, so extracting
 * a save drops them along with the included source: the round trip is clean.
 *
 * Nested includes (a file that itself requires another) get their own block
 * inside their parent's (since 04/12/2026): before, a script made of one
 * top-level include (the computer screen: Screen and the twenty files it
 * requires) still piled every file's locals into one block, 245 of them.
 * The parent's locals declared before the require stay visible inside the
 * child's block, as before; only the child's own locals end with it.
 */

const MARKER = /^----#include\s+(\S+)/;

export function scopeIncludes(script: string): string {
  const lines = script.split('\n');
  const output: string[] = [];
  const stack: string[] = [];
  for (const line of lines) {
    const match = line.match(MARKER);
    if (!match) {
      output.push(line);
      continue;
    }
    const name = match[1];
    if (stack.length && stack[stack.length - 1] === name) {
      stack.pop();
      output.push(`end -- scope: ${name}`);
      output.push(line);
    } else {
      stack.push(name);
      output.push(line);
      output.push(`do -- scope: ${name}`);
    }
  }
  if (stack.length) {
    throw new Error(`Unclosed #include ${stack[stack.length - 1]}`);
  }
  return output.join('\n');
}

function scopeObjects(states: ObjectState[] | undefined): void {
  for (const state of states || []) {
    if (state.LuaScript) {
      state.LuaScript = scopeIncludes(state.LuaScript);
    }
    scopeObjects(state.ContainedObjects);
    if (state.States) {
      scopeObjects(Object.values(state.States));
    }
  }
}

export function scopeAllIncludes(save: SaveState): void {
  if (save.LuaScript) {
    save.LuaScript = scopeIncludes(save.LuaScript);
  }
  scopeObjects(save.ObjectStates);
}
