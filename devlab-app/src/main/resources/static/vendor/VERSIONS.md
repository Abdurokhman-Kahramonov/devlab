# Vendored frontend files

No npm, no build step (project.md rule 3). Fonts are self-hosted too: the CSP allows only
`font-src 'self'`, and devlab never calls Google Fonts. The OFL licence ships next to the fonts. Files are copied as published, pinned, and verified by
SHA-256. To update: download the new version from the same URL pattern, update this table, and
mention it in the PR.

| File | Package | Version | License | Source | SHA-256 |
|---|---|---|---|---|---|
| `htmx.min.js` | htmx.org | 2.0.11 | 0BSD | https://cdn.jsdelivr.net/npm/htmx.org@2.0.11/dist/htmx.min.js | `d6fdc75f204e6bdefa99b69bf1e6d4ac69b8a364f77929f45c13476b4000f717` |
| `xterm.js` | @xterm/xterm | 6.0.0 | MIT | https://cdn.jsdelivr.net/npm/@xterm/xterm@6.0.0/lib/xterm.js | `14903579ff54664cd72f8e8699e6961a6272c21863ec1c3b118cdc8af5d4a972` |
| `xterm.css` | @xterm/xterm | 6.0.0 | MIT | https://cdn.jsdelivr.net/npm/@xterm/xterm@6.0.0/css/xterm.css | `854a7c0fb70e8b1a083c16797ab827299fb18744f5ad34f227b48337e33293c6` |
| `addon-fit.js` | @xterm/addon-fit | 0.11.0 | MIT | https://cdn.jsdelivr.net/npm/@xterm/addon-fit@0.11.0/lib/addon-fit.js | `ba3ea256ce0620a0992a197d6c9baea64823fc93d8da07a9e366ca9943c18527` |
| `fonts/Geist-Regular.woff2` | Geist (vercel/geist-font) | 1.9.2 | OFL-1.1 | https://raw.githubusercontent.com/vercel/geist-font/v1.9.2/fonts/Geist/webfonts/Geist-Regular.woff2 | `12e7c80de776bc74044973a26bb96842ca4bfe9e16fc6128fa5c6420e8e1d8fc` |
| `fonts/Geist-Medium.woff2` | Geist (vercel/geist-font) | 1.9.2 | OFL-1.1 | https://raw.githubusercontent.com/vercel/geist-font/v1.9.2/fonts/Geist/webfonts/Geist-Medium.woff2 | `ed653645d0ea78ec2aeda9d705158e9c6b323efe507e0ab25cc483ae9182e97d` |
| `fonts/Geist-SemiBold.woff2` | Geist (vercel/geist-font) | 1.9.2 | OFL-1.1 | https://raw.githubusercontent.com/vercel/geist-font/v1.9.2/fonts/Geist/webfonts/Geist-SemiBold.woff2 | `162dcce19c895344a8eeee8482017d975f8e555d90da21d4343e31e8c9334d79` |
| `fonts/GeistMono-Regular.woff2` | Geist (vercel/geist-font) | 1.9.2 | OFL-1.1 | https://raw.githubusercontent.com/vercel/geist-font/v1.9.2/fonts/GeistMono/webfonts/GeistMono-Regular.woff2 | `67b27e8a75395c074cc23656acf208ccd69e674da4cad2c7d6dfa254272ad7e8` |
| `fonts/GeistMono-Medium.woff2` | Geist (vercel/geist-font) | 1.9.2 | OFL-1.1 | https://raw.githubusercontent.com/vercel/geist-font/v1.9.2/fonts/GeistMono/webfonts/GeistMono-Medium.woff2 | `b016f0d4235f40bfb246363f3cad04a90b88fe35b67ce764be9391b5fa57791a` |
| `fonts/Geist-OFL.txt` | Geist (vercel/geist-font) | 1.9.2 | OFL-1.1 | https://raw.githubusercontent.com/vercel/geist-font/v1.9.2/OFL.txt | `021caa749f89fecd7c2e40a50499de29e84d2bc19251659b47d499c2fbfffc17` |

Verify: `sha256sum -c` against the table, e.g.
`echo "<sha>  htmx.min.js" | sha256sum -c -`.
