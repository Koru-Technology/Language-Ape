# Readability.js

`Readability.js` is Mozilla's [Readability](https://github.com/mozilla/readability), the library
behind Firefox Reader View, copied unchanged from release **0.6.0**
(commit [`04fd32f`](https://github.com/mozilla/readability/tree/04fd32f72b448c12b02ba6c40928b67e510bac49),
2025-03-03). It is © 2010 Arc90 Inc and Mozilla contributors, licensed under the
[Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0) (see `LICENSE` beside it), which
is compatible with Language Ape's AGPL-3.0.

`ArticleImporter` runs it in an offscreen `WKWebView` to pull an article's text out of a web page.
To update it, replace the file with the `Readability.js` of a newer tagged release, update the
version above and the Acknowledgements entry in `CreditsView`, and run `ArticleImporterTests`.
