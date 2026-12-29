# FinePrint 2.5 for Mac

Build from source using the instructions in the [repository README](../README.md). Requires macOS 13 or later; the build includes Apple silicon and Intel executables.

## Messy → Clean

FinePrint has **one window with two resizable sections**. Paste into **Messy** on the left; automatically indented, syntax-colored output appears in **Clean** on the right. Drag the divider to change their widths.

Choose **Text** in Clean for formatted text, or **Tree** to explore the original response as collapsible objects, arrays, dictionaries, and SDK fields. Expand containers individually and select a row to generate its access code below. The tree preserves the original response structure and paths; the Formatted/JSON text controls determine the copied or saved text representation.

The header separately shows **Input Format**, **Nested Structure**, and **JSON: Yes/No**. Python `[{'id': 1}]` is **List → Dictionary**. Valid JSON `[{"id":1}]` is **Array (list) → Object (dictionary)** with **JSON: Yes**. Your tool-call example is **List → ResponseFunctionToolCall object**, with **JSON: No**. An **Embedded JSON** row shows `response[0].arguments → JSON string → Object (dictionary)`. Selecting a container or JSON string also shows its specific type in the inspector. Strictly valid JSON is labeled JSON, even if it is also a valid Python literal. The JSON output tab does not change the classification of the pasted source.

## Select a value to get its access code

1. Select a value or key in Clean's **Text** view, or select a row in **Tree** view. Clicking inside a text value also works.
2. The **Get this value** text box below the editors shows its **Python**, **JavaScript**, **JSONPath**, or **jq** access expression.
3. For Python or JavaScript, edit the response-variable field to the name holding your already-parsed response, such as `result` or `data`. Code and the source-path breadcrumb update immediately. The name is validated for the selected language; invalid names show an explanation instead of invalid code.
4. Click **Copy code** to use the generated expression in your project.

For example, selecting `42` inside `{"data":{"items":[{"details":{"x":42}}]}}` with the variable set to `result` gives:

```python
value = result["data"]["items"][0]["details"]["x"]
```

Python SDK object representations use attributes. In your original tool-call example, selecting the function name gives `value = response[0].name` when the variable is `response`.

The `arguments` field in your example is a JSON **string**. Enable **Decode JSON strings**, then select `A102` to get:

```python
import json

value = json.loads(response[0].arguments)["order_id"]
```

JavaScript uses `JSON.parse(...)` for the same case and assumes equivalent objects and arrays. Selection uses exact text positions, so repeated values, array indexes, and Unicode text are handled separately.

## JSONPath and jq queries

JSONPath starts at **`$`** and jq starts at **`.`**. These roots are fixed by their query syntax, so the response-variable field applies only to Python and JavaScript.

For the nested `42` example, JSONPath is:

```text
$["data"]["items"][0]["details"]["x"]
```

The corresponding jq filter is:

```jq
.["data"]["items"][0]["details"]["x"]
```

Run JSONPath/jq against the **JSON text representation with Decode JSON strings off**. For valid JSON input, this represents the original data. Python SDK objects have no direct JSONPath/jq runtime equivalent; FinePrint queries their serialized JSON representation, where named SDK fields are inside **`$fields`**. For example, the function name in your tool-call response is addressed as `$[0]["$fields"]["name"]` in JSONPath.

Standard JSONPath cannot parse JSON stored inside a string. If you select an inner value of a decoded string, JSONPath shows an explanation. Use Python, JavaScript, or jq instead; jq applies **`fromjson`** when traversing an encoded JSON string. The generated query addresses the selected value; it is not an array-wide wildcard search.

Python and JavaScript paths refer to the **original response**, including when the JSON view adds `$type` and `$fields` metadata. JSONPath/jq use the serialized JSON target described above. Generated metadata, duplicate string dictionary keys, and constructor positional arguments without known attribute names show an explanation rather than an invented access path. Python dictionary keys that have no corresponding access form in the selected language show an explanation.

## Appearance, formatting, and shortcuts

Choose **System**, **Light**, or **Dark** in the header. Dark mode uses Doctor Doom-inspired emerald buttons and controls (#3DC878). Light mode uses Captain America-inspired blue buttons and controls (#205DA8). Code highlighting, editor selections, and decorative accents use the separate Dracula palette, including pink keywords. Button colors do not recolor code. The repeated window title is hidden, keeping the native window controls and the FinePrint header. The appearance choice and window geometry are remembered. Input content is not saved.

Use the Examples menu for SDK tool calls, nested JSON, or Python lists of dictionaries.

- **Text / Tree:** switch between formatted output and collapsible exploration.
- **Formatted / JSON:** preserve Python notation or convert to JSON. JSON conversion keeps object names in `$type`, keyword arguments in `$fields`, and positional arguments in `$args`; tuples become arrays.
- **2 / 4 spaces:** choose indentation.
- **Decode JSON strings:** expand JSON-encoded string values. This changes those value types in displayed, copied, and saved output. Dictionary keys keep their original types.
- **Command–1 / Command–2:** focus Messy / Clean.
- **Command–Return:** reformat.
- **Shift–Command–C:** copy Clean.
- **Option–Command–C:** copy access code.
- **Command–S:** save Clean as JSON or text.
- **Command–F:** find text in Clean; Tree switches to Text for searching.

The app runs locally, never executes pasted input, and makes no network requests. Input is limited to 1 MB and 128 nesting levels. It supports common Python literal and constructor representations rather than arbitrary Python code.

## Source and verification

Source is in this repository. With Apple's command-line tools installed, run `./build.sh` to build the universal app and `./test.sh` to run the **281 formatter and value-access checks**. `./test-ui.sh` runs native interface and tree-model checks on Apple silicon; it opens a temporary test window and exits.

The interface passed **35 native UI checks**, plus **22 tree-model checks**. The packaged universal executable and its extracted code signature were verified. This is a locally built, ad-hoc-signed app, not an Apple-notarized distribution. If macOS blocks an extracted copy, attempt to open it, then use **System Settings → Privacy & Security → Open Anyway** for FinePrint.

The source is organized into parsing (`Formatter.swift`), value access and queries (`Inspection.swift`), collapsible exploration (`Tree.swift`), color and controls (`Design.swift`), native editing (`Editor.swift`), interface views (`Views.swift`), and application state and lifecycle (`App.swift`). Run `python3 make-icon.py` to regenerate the icon resource from `AppIcon.png`.

See the repository README for a feature overview and contribution instructions.

Query references: [JSONPath RFC 9535](https://www.rfc-editor.org/rfc/rfc9535.html) and the [jq manual](https://jqlang.org/manual/).

## Selected-value confirmation (source version 2.6)

The Selected Value box beside the snippet shows the exact selected value, with strings quoted. Both boxes update together in Text and Tree. Use Examples → Literal dotted key vs nested key to compare `response["user.name"]` with `response["user"]["name"]`. The v2.5 packaged release predates this feature; build current main to try it.

## Inspector drawer

Click the chevron/Get this value header or press Option–Command–I to collapse or reopen the lower inspector. It retains your selection, variable name, language, snippet, and value.

Unwrapped field=value model dumps are supported in source version 2.9, including nested Tool(...) values and backslash/newline continuations between tokens. JSON view uses direct root keys; named nested objects use $fields.
