<p align="center"><img src="AppIcon.png" alt="FinePrint icon" width="100"></p>

# FinePrint

**Turn messy API responses into clean, readable data—and get the code to access any value.**

FinePrint is a native macOS app for formatting and exploring JSON, Python dictionaries, lists, tuples, and SDK object representations. Paste into **Messy**, inspect the result in **Clean**, and select a value to generate its access expression.

![FinePrint in Dark mode](assets/dark.png)

## What it can do

- **Format as you type.** Clean indentation, syntax highlighting, line numbers, two- or four-space indentation, and text search.
- **Identify input.** Show JSON Yes/No, nested structures such as `List → Dictionary`, and embedded JSON strings with their paths.
- **Explore a collapsible tree.** Expand objects, arrays, dictionaries, and SDK fields. Select any row to inspect its value and access path.
- **Generate extraction code.** Choose Python, JavaScript, JSONPath, or jq. Customize the response variable for Python and JavaScript.
- **Inspect JSON inside strings.** Decode values such as a tool call's `arguments` field. Python uses `json.loads`, JavaScript uses `JSON.parse`, and jq uses `fromjson` in the generated expression.
- **Convert, copy, and save.** Preserve Python notation or convert to JSON, copy the formatted output or access code, and save a local file.
- **Choose your appearance.** System, Light, and Dark modes; green controls in Dark mode, blue controls in Light mode, and independent Dracula-style syntax colors with pink highlights.
- **Keep data local.** No accounts, network requests, clipboard monitoring, or automatic input history. Nothing pasted is executed.

## Confirm the selected value

Current source (2.9) shows a **Selected Value** box beside the generated snippet. Strings remain quoted, and selecting another value updates both boxes together. The packaged 2.5 download predates this feature; build the current source to use it.

Try **Examples → Literal dotted key vs nested key**:

```json
{"user.name":"literal key value","user":{"name":"nested value"}}
```

- `response["user.name"]` selects `"literal key value"`.
- `response["user"]["name"]` selects `"nested value"`.

The distinction is covered by regression checks in Python, JavaScript, JSONPath, jq, and both text/tree selection.

## Example

Paste:

```json
{"data":{"orders":[{"details":{"total":42}}]}}
```

Select `42` and set your response variable to `result`:

```python
value = result["data"]["orders"][0]["details"]["total"]
```

Or select jq:

```jq
.["data"]["orders"][0]["details"]["total"]
```

![Collapsible tree and jq output](assets/tree.png)

## Download and install

[**Download FinePrint 2.5 for Mac**](https://github.com/PromitXI/FinePrint/releases/download/v2.5/FinePrint-2.5-Mac.zip) · [Release notes and checksums](https://github.com/PromitXI/FinePrint/releases/tag/v2.5)

Unzip the download, drag **FinePrint.app** into **Applications**, and open it. Quit any older running copy first. Requires macOS 13 or later; the same download supports Apple silicon and Intel Macs.

The app is ad-hoc signed and not Apple-notarized. If macOS blocks it, attempt to open it once, then use **System Settings → Privacy & Security → Open Anyway**. See the release notes for details.

## Build and run

Requires **macOS 13 or later** and Apple's command-line developer tools. There are no third-party app dependencies.

```sh
xcode-select --install # If developer tools are not already installed

git clone https://github.com/PromitXI/FinePrint.git
cd FinePrint
./build.sh
open build/FinePrint.app
```

The build script produces a universal app for **Apple silicon and Intel** and ad-hoc signs it locally. Move `build/FinePrint.app` to Applications if desired. Locally built copies are not Apple-notarized distributions.

## Verify changes

```sh
./test.sh
./test-ui.sh
```

`test.sh` runs 338 formatter and access/query checks, including executing generated jq filters. It requires jq at `/usr/bin/jq`. The app itself does not depend on jq.

`test-ui.sh` runs 22 tree-model checks and 54 native interface checks on Apple silicon. It opens a temporary test window, exercises the interface, and exits. Reports and screenshots are written to the system temporary directory; set `FINEPRINT_UI_TEST_OUTPUT` to choose another folder.

## Query semantics and limits

Python and JavaScript expressions address the original response. JSONPath and jq address the JSON representation with **Decode JSON strings off**; SDK fields are represented inside `$fields`. Standard JSONPath cannot decode JSON strings, so FinePrint explains that limitation and offers jq/Python/JavaScript instead. Invalid variable names, ambiguous duplicate string keys, and unsupported paths show explanations rather than misleading code.

Input is limited to **1 MB** and **128 nesting levels**. Python support covers common literal and SDK constructor representations, not arbitrary Python programs. Valid JSON is labeled JSON even when it is also a valid Python literal.

See the [usage guide](docs/USAGE.md) for shortcuts and details.

## Project structure

| File | Purpose |
| --- | --- |
| `Sources/Formatter.swift` | Parsing, format detection, and pretty printing |
| `Sources/Inspection.swift` | Exact value ranges, access paths, variable validation, and snippets |
| `Sources/Tree.swift` | Lazy tree nodes and native disclosure/selection controls |
| `Sources/Editor.swift` | Native text views, highlighting, and line-number gutters |
| `Sources/Design.swift` | Adaptive palette and shared controls |
| `Sources/Views.swift` | Application interface |
| `Sources/App.swift` | Shared state and macOS application lifecycle |

## Contributing

Issues and pull requests are welcome. Describe the expected behavior and include a minimal reproducible input with private data removed. Run the checks relevant to your change before submitting a PR. Parser or query changes should include regression cases; interface changes should include a screenshot when useful.

## License

[MIT](LICENSE) — use, modify, and redistribute FinePrint, including commercially, under the license terms.

The icon was generated with OpenAI image generation and is included with the project. The app uses Apple's system frameworks and fonts; those remain subject to Apple's terms.

Click the chevron beside **Get this value** to collapse or reopen the value-inspector drawer, or press **Option–Command–I**. The editor panes gain the freed space; selected data, snippet, and variable settings remain available when reopened.

Both pane headers include a **Copy** button: Messy copies the full original input, and Clean copies the full formatted output. The buttons briefly show **Copied** after use.

## Python model field dumps

Current source also accepts unwrapped `field=value` output, including nested SDK constructors and backslash/newline continuations between tokens. Try **Examples → Python field=value model output**. Fields are indented individually without inventing a model class name. JSON conversion creates a plain root object; named nested constructors retain the existing `$type` / `$fields` representation. For example, selecting a nested tool name gives `response.tools[0].name` in Python and `.["tools"][0]["$fields"]["name"]` in jq. Duplicate fields and incomplete input are rejected. The v2.5 packaged download predates this feature; build main to use it.
