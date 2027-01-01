import assert from 'node:assert/strict';
import {existsSync, readFileSync} from 'node:fs';
import {test} from 'node:test';

const repo = new URL('../../', import.meta.url);
const exists = (path) => existsSync(new URL(path, repo));
const read = (path) => readFileSync(new URL(path, repo), 'utf8');
const redirects = JSON.parse(read('.github/pages/redirects.json'));

const en = 'docs/prompt-engineering';
const fa = 'website/i18n/fa/docusaurus-plugin-content-docs/current/prompt-engineering';

test('preserves the bilingual prompt-engineering guides and redirects', () => {
  for (const id of ['multimodal-prompting', 'code-prompting']) {
    assert.ok(exists(`${en}/${id}.md`), `en:${id}`);
    assert.ok(exists(`${fa}/${id}.md`), `fa:${id}`);
    const path = `/prompt-engineering/${id}`;
    assert.deepEqual(redirects.routes.find(([from]) => from === path), [
      path, `/en/ai-toolkit${path}`, 'en',
    ]);
    assert.deepEqual(redirects.routes.find(([from]) => from === `/fa${path}`), [
      `/fa${path}`, `/ai-toolkit${path}`, 'fa',
    ]);
  }
  for (const title of ['Multimodal prompting', 'Code prompting']) {
    assert.ok(read(`${en}/index.md`).includes(title));
  }
  for (const title of ['پرامپت‌نویسی چندوجهی', 'پرامپت‌نویسی برای کد']) {
    assert.ok(read(`${fa}/index.md`).includes(title));
  }
});

test('keeps named one-shot coverage synchronized', () => {
  for (const directory of [en, fa]) {
    assert.ok(read(`${directory}/patterns.md`).includes('## One-shot prompting'));
    assert.ok(read(`${directory}/glossary-and-references.md`).includes('| One-shot |'));
  }
});

test('keeps obsolete shutdown wording out of the model guides', () => {
  for (const directory of [en, fa]) {
    const controls = read(`${directory}/api-and-model-controls.md`);
    assert.ok(!controls.includes('is scheduled to shut down on'));
    assert.ok(!controls.includes('shutdown برنامه‌ریزی شده است'));
  }
});
