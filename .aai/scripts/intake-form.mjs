#!/usr/bin/env node
import { fileURLToPath } from 'node:url';
import { startIntake } from './intake-csv.mjs';
import { realOrResolve } from './lib/csv-broker.mjs';

const entrypoint = fileURLToPath(import.meta.url);
if (process.argv[1] && realOrResolve(process.argv[1]) === realOrResolve(entrypoint)) {
  startIntake({ kind: 'form', entrypoint });
}
