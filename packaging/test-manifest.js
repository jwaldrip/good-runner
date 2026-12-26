// Test-only key, never a release signing credential.
const { createPrivateKey, sign } = require('node:crypto');
const { writeFileSync } = require('node:fs');
const { join } = require('node:path');
const dir = process.argv[2];
if (!dir) throw new Error('fixture directory required');
const seed = Buffer.from('0123456789abcdef0123456789abcdef');
const der = Buffer.concat([Buffer.from('302e020100300506032b657004220420', 'hex'), seed]);
const key = createPrivateKey({ key: der, format: 'der', type: 'pkcs8' });
let manifest = `ghcr.io/example/job@sha256:${'a'.repeat(64)}\n`;
if (process.argv[3] === 'windows') manifest += `ghcr.io/example/good-runner-job:windows@sha256:${'b'.repeat(64)}\n`;
const signature = sign(null, Buffer.from(`good-runner-images-v1\n${manifest}`), key);
writeFileSync(join(dir, 'images.manifest'), manifest);
writeFileSync(join(dir, 'images.manifest.sig'), signature.toString('base64'));
