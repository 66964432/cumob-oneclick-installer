// Minimal upstream package fixture for installer tests. No HTTP or generation.
import fs from 'node:fs';
import path from 'node:path';

const root = process.argv[2];
const put = (file, value) => {
  const dest = path.join(root, file);
  fs.mkdirSync(path.dirname(dest), { recursive: true });
  fs.writeFileSync(dest, value);
};
put('SKILL.md', '---\nname: cumob-media-generation\ndescription: Installer fixture.\n---\n');
put('VERSION', 'test-fixture\n');
for (const file of ['generate-image.mjs', 'generate-video.mjs', 'generate-antigravity.mjs']) put(`scripts/${file}`, '// installer fixture\n');
put('scripts/generate.mjs', `if (!process.argv.includes('--antigravity') || !process.argv.includes('--help')) process.exit(1);\n`);
put('mcp-server/package.json', '{"name":"cumob-mcp-fixture","version":"1.0.0"}\n');
put('mcp-server/package-lock.json', '{"name":"cumob-mcp-fixture","version":"1.0.0","lockfileVersion":3,"packages":{"":{"name":"cumob-mcp-fixture","version":"1.0.0"}}}\n');
put('mcp-server/index.mjs', `import readline from 'node:readline';
for await (const line of readline.createInterface({ input: process.stdin })) {
  const request = JSON.parse(line);
  if (request.id === undefined) continue;
  const result = request.method === 'initialize' ? { protocolVersion: '2024-11-05' } :
    { tools: [{ name: 'generate_image' }, { name: 'generate_video' }] };
  console.log(JSON.stringify({ jsonrpc: '2.0', id: request.id, result }));
}
`);
