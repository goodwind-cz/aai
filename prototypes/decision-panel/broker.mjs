// Prototype and installed intake share one transport implementation.
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { brokerMain } from '../../.aai/scripts/lib/csv-broker.mjs';
export { DecisionBroker, serve } from '../../.aai/scripts/lib/csv-broker.mjs';
if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  brokerMain().catch(error => {
    process.stderr.write(`${JSON.stringify({ error: error.message })}\n`);
    process.exitCode = 1;
  });
}
