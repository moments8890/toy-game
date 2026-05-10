import { defineConfig } from 'vitepress'
import { withMermaid } from 'vitepress-plugin-mermaid'
import * as fs from 'node:fs'
import * as path from 'node:path'
import { fileURLToPath } from 'node:url'

// VitePress config for the lmzy design-doc wiki.
//
// Markdown source lives in /docs at the repo root. Both this config
// file and node_modules sit at the repo root too — that keeps standard
// node module resolution working from docs/ without aliases or
// hoisting hacks.
//
// Mermaid is wired in via vitepress-plugin-mermaid so the state
// machines in FARMING / MINING / FORGE render natively.
//
// Auto-sidebar — any .md file dropped into docs/superpowers/specs/ or
// docs/superpowers/plans/ shows up in the sidebar without editing this
// config. Title comes from the file's first H1 (so spec/plan headers
// drive what readers see). Curated top-level groups (Vision/Systems/
// Production) stay hand-managed since their labels are renames, not
// filename-derived.

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const DOCS_ROOT = path.resolve(__dirname, '..', 'docs')

function readH1(absPath: string): string | undefined {
  try {
    const body = fs.readFileSync(absPath, 'utf-8').replace(/^---[\s\S]*?---\n?/, '')
    const match = body.match(/^#\s+(.+)$/m)
    return match ? match[1].trim() : undefined
  } catch {
    return undefined
  }
}

// Auto-discover every .md (except index.md) directly under docs/<relDir>
// and turn them into sidebar items, sorted alphabetically (YYYY-MM-DD
// prefixes mean the sort is also chronological).
function autoSidebar(relDir: string): { text: string; link: string }[] {
  const absDir = path.join(DOCS_ROOT, relDir)
  if (!fs.existsSync(absDir)) return []
  return fs
    .readdirSync(absDir)
    .filter(f => f.endsWith('.md') && f !== 'index.md')
    .sort()
    .map(f => {
      const slug = f.replace(/\.md$/, '')
      const text = readH1(path.join(absDir, f)) ?? slug
      return { text, link: `/${relDir}/${slug}` }
    })
}
export default withMermaid(
  defineConfig({
    title: 'lmzy',
    description: 'Design docs for the lmzy Godot project',

    srcDir: './docs',
    cleanUrls: true,
    outDir: './.vitepress/dist',
    cacheDir: './.vitepress/cache',

    // Many existing design docs cross-reference each other with
    // bare `FARMING_DESIGN.md` mentions inside backticks. Those
    // aren't real links so they don't need to resolve; this just
    // prevents the build from failing on partially-converted refs.
    ignoreDeadLinks: true,

    themeConfig: {
      nav: [
        { text: 'Home', link: '/' },
        { text: 'GDD', link: '/GDD' },
        { text: 'Systems', link: '/FARMING_DESIGN' },
      ],

      sidebar: [
        {
          text: 'Vision',
          items: [
            { text: 'Game Design Document', link: '/GDD' },
          ],
        },
        {
          text: 'Systems',
          items: [
            { text: 'Farming', link: '/FARMING_DESIGN' },
            { text: 'Mining', link: '/MINING_DESIGN' },
            { text: 'Forge / Tool tiers', link: '/FORGE_DESIGN' },
            { text: 'Drop & pickup', link: '/DROP_SYSTEM' },
          ],
        },
        {
          text: 'Production',
          items: [
            { text: 'Asset pipeline', link: '/ASSET_PIPELINE' },
          ],
        },
        {
          text: 'Specs',
          collapsed: false,
          items: autoSidebar('superpowers/specs'),
        },
        {
          text: 'Plans',
          collapsed: true,
          items: autoSidebar('superpowers/plans'),
        },
      ],

      search: {
        provider: 'local',
      },

      outline: {
        level: [2, 3],
      },
    },
  })
)
