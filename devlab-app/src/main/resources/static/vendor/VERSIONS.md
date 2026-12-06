# Vendored frontend files

No npm, no build step (project.md rule 3). Files are copied as published, pinned, and verified by
SHA-256. To update: download the new version from the same URL pattern, update this table, and
mention it in the PR.

| File | Package | Version | License | Source | SHA-256 |
|---|---|---|---|---|---|
| `htmx.min.js` | htmx.org | 2.0.11 | 0BSD | https://cdn.jsdelivr.net/npm/htmx.org@2.0.11/dist/htmx.min.js | `d6fdc75f204e6bdefa99b69bf1e6d4ac69b8a364f77929f45c13476b4000f717` |
| `alpine.min.js` | alpinejs | 3.17.6 | MIT | https://cdn.jsdelivr.net/npm/alpinejs@3.17.6/dist/cdn.min.js | `ec12bbfe1107631b4947819a300ba3a10d648ce440902b66e791f97c044c23fe` |
| `xterm.js` | @xterm/xterm | 6.0.0 | MIT | https://cdn.jsdelivr.net/npm/@xterm/xterm@6.0.0/lib/xterm.js | `14903579ff54664cd72f8e8699e6961a6272c21863ec1c3b118cdc8af5d4a972` |
| `xterm.css` | @xterm/xterm | 6.0.0 | MIT | https://cdn.jsdelivr.net/npm/@xterm/xterm@6.0.0/css/xterm.css | `854a7c0fb70e8b1a083c16797ab827299fb18744f5ad34f227b48337e33293c6` |
| `addon-fit.js` | @xterm/addon-fit | 0.11.0 | MIT | https://cdn.jsdelivr.net/npm/@xterm/addon-fit@0.11.0/lib/addon-fit.js | `ba3ea256ce0620a0992a197d6c9baea64823fc93d8da07a9e366ca9943c18527` |

Verify: `sha256sum -c` against the table, e.g.
`echo "<sha>  htmx.min.js" | sha256sum -c -`.
