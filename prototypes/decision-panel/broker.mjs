// Prototype and installed intake share one transport implementation.
import { fileURLToPath } from 'node:url';
import { brokerMain, realOrResolve } from '../../.aai/scripts/lib/csv-broker.mjs';
export { DecisionBroker, serve } from '../../.aai/scripts/lib/csv-broker.mjs';
if (process.argv[1] && realOrResolve(process.argv[1]) === realOrResolve(fileURLToPath(import.meta.url))) {
  brokerMain().catch(error => {
    process.stderr.write(`${JSON.stringify({ error: error.message })}\n`);
    process.exitCode = 1;
  });
}
