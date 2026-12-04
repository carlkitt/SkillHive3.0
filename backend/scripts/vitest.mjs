// Runs Vitest from this folder with an upper-case Windows drive letter.
//
// VS Code terminals on Windows often start in "c:\..." while Vite normalises paths to "C:/...".
// Vitest then loads two copies of itself and every suite fails with
// "Vitest failed to find the runner". Starting it from "C:\..." avoids that.
// On macOS and Linux this is a plain pass-through.
import { spawnSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const backendRoot = path
  .resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
  .replace(/^[a-z]:/, (drive) => drive.toUpperCase());

const result = spawnSync(
  process.execPath,
  [path.join(backendRoot, 'node_modules', 'vitest', 'vitest.mjs'), ...process.argv.slice(2)],
  { cwd: backendRoot, stdio: 'inherit' },
);

process.exit(result.status ?? 1);
