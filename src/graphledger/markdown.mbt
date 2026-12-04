///|
/// A source document and its content, used by the pure Markdown importer.
pub(all) struct MarkdownFile {
  path : String
  content : String
} derive(FromJson)

///|
pub extend MarkdownFile with @json.FromJson::{from_json}

///|
fn has_prefix(value : String, prefix : String) -> Bool {
  let chars = value.iter().to_array()
  let expected = prefix.iter().to_array()
  if chars.length() < expected.length() {
    return false
  }
  for i = 0; i < expected.length(); i = i + 1 {
    if chars[i] != expected[i] {
      return false
    }
  }
  true
}

///|
fn source_directory(path : String) -> String {
  let mut result = ""
  for c in path {
    if c == '/' || c == '\\' {
      result = result + "/"
    } else {
      result = result + c.to_string()
    }
  }
  match result.split_once("/") {
    None => ""
    Some(_) => {
      let chars = result.iter().to_array()
      let mut last = -1
      for i = 0; i < chars.length(); i = i + 1 {
        if chars[i] == '/' {
          last = i
        }
      }
      if last < 0 {
        ""
      } else {
        String::from_array(chars[:last])
      }
    }
  }
}

///|
fn normalize_link(source : String, raw_target : String) -> String? {
  let target = raw_target.trim(chars=" \t\r\n<>").to_owned()
  if target == "" ||
    has_prefix(target, "#") ||
    has_prefix(target, "http://") ||
    has_prefix(target, "https://") ||
    has_prefix(target, "mailto:") ||
    has_prefix(target, "data:") ||
    target.contains("://") ||
    has_prefix(target, "//") {
    return None
  }
  let target_chars = target.iter().to_array()
  let mut end = target_chars.length()
  for i = 0; i < target_chars.length(); i = i + 1 {
    if target_chars[i] == '#' || target_chars[i] == '?' {
      end = i
      break
    }
  }
  if end == 0 {
    return None
  }
  let clean = String::from_array(target_chars[:end])
  let normalized_slashes = clean.replace(old="\\", new="/")
  let combined = if has_prefix(normalized_slashes, "/") {
    let chars = normalized_slashes.iter().to_array()
    String::from_array(chars[1:])
  } else {
    let directory = source_directory(source)
    if directory == "" {
      normalized_slashes
    } else {
      directory + "/" + normalized_slashes
    }
  }
  let parts : Array[String] = []
  for view in combined.split("/") {
    let part = view.to_owned()
    if part == "" || part == "." {
      continue
    }
    if part == ".." {
      if parts.length() > 0 && parts[parts.length() - 1] != ".." {
        ignore(parts.pop())
      } else {
        parts.push("..")
      }
    } else {
      parts.push(part)
    }
  }
  if parts.length() == 0 {
    None
  } else {
    Some(parts.join("/"))
  }
}

///|
fn inline_links(line : String) -> Array[(String, String)] {
  let chars = line.iter().to_array()
  let result : Array[(String, String)] = []
  let mut cursor = 0
  while cursor + 3 < chars.length() {
    if chars[cursor] == '`' {
      cursor += 1
      while cursor < chars.length() && chars[cursor] != '`' {
        cursor += 1
      }
      cursor += 1
      continue
    }
    if chars[cursor] != '[' ||
      (cursor > 0 && (chars[cursor - 1] == '!' || chars[cursor - 1] == '\\')) {
      cursor = cursor + 1
      continue
    }
    let mut label_end = cursor + 1
    while label_end < chars.length() && chars[label_end] != ']' {
      label_end = label_end + 1
    }
    if label_end + 1 >= chars.length() || chars[label_end + 1] != '(' {
      cursor = cursor + 1
      continue
    }
    let mut target_end = label_end + 2
    while target_end < chars.length() && chars[target_end] != ')' {
      target_end = target_end + 1
    }
    if target_end >= chars.length() {
      cursor = cursor + 1
      continue
    }
    let label = String::from_array(chars[cursor + 1:label_end])
    let target = String::from_array(chars[label_end + 2:target_end])
    result.push((label, target))
    cursor = target_end + 1
  }
  result
}

///|
/// Recognize the fenced code block delimiter at the start of a line, following
/// CommonMark: a run of at least three backticks or tildes, where a backtick
/// fence may not carry a backtick in its info string. Returns the fence
/// character, the length of the run and the info string (empty for a line that
/// can close a block). Indentation is ignored so fences nested in lists work.
fn fence_marker(line : String) -> (String, Int, String)? {
  let chars = line.iter().to_array()
  let mut start = 0
  while start < chars.length() && (chars[start] == ' ' || chars[start] == '\t') {
    start = start + 1
  }
  let mut stop = chars.length()
  while stop > start &&
        (
          chars[stop - 1] == ' ' ||
          chars[stop - 1] == '\t' ||
          chars[stop - 1] == '\r'
        ) {
    stop = stop - 1
  }
  if stop - start < 3 || (chars[start] != '`' && chars[start] != '~') {
    return None
  }
  let fence_char = chars[start]
  let mut end = start
  while end < stop && chars[end] == fence_char {
    end = end + 1
  }
  if end - start < 3 {
    return None
  }
  let info = String::from_array(chars[end:stop])
  if fence_char == '`' && info.contains("`") {
    return None
  }
  Some((fence_char.to_string(), end - start, info))
}

///|
/// Build a document-reference graph from already-loaded Markdown files.
/// This pure API keeps filesystem traversal out of the MoonBit analysis core.
pub fn markdown_graph(files : Array[MarkdownFile]) -> Result[Graph, String] {
  let files = files.copy()
  for i = 1; i < files.length(); i = i + 1 {
    let current = files[i]
    let mut j = i
    while j > 0 && string_before(current.path, files[j - 1].path) {
      files[j] = files[j - 1]
      j = j - 1
    }
    files[j] = current
  }
  let nodes : Array[Node] = []
  let edges : Array[Edge] = []
  let documents : Map[String, Bool] = Map([])
  for file in files {
    let path = file.path.replace(old="\\", new="/")
    if path == "" {
      return Err("Markdown file path cannot be empty")
    }
    if documents.contains(path) {
      return Err("duplicate Markdown path: " + path)
    }
    documents[path] = true
    nodes.push({
      id: path,
      kind: "document",
      label: path,
      source: path,
      properties: Json::empty_object(),
    })
  }
  let missing : Map[String, Bool] = Map([])
  for file in files {
    let mut link_number = 0
    // An open fence is identified by its character and the length of its run.
    let mut fence_char = ""
    let mut fence_length = 0
    let source = file.path.replace(old="\\", new="/")
    let mut line_number = 0
    for line_view in file.content.split("\n") {
      line_number = line_number + 1
      let line = line_view.to_owned()
      if fence_char != "" {
        // Only the same character, a run at least as long as the opening fence
        // and nothing but whitespace after it closes the block. Shorter runs
        // and lines carrying an info string are ordinary code content.
        match fence_marker(line) {
          Some((char, length, info)) =>
            if char == fence_char &&
              length >= fence_length &&
              info.trim(chars=" \t") == "" {
              fence_char = ""
            }
          None => ()
        }
        continue
      }
      match fence_marker(line) {
        Some((char, length, _)) => {
          fence_char = char
          fence_length = length
          continue
        }
        None => ()
      }
      for (label, raw_target) in inline_links(line) {
        match normalize_link(source, raw_target) {
          None => ()
          Some(target) => {
            if !documents.contains(target) && !missing.contains(target) {
              missing[target] = true
              nodes.push({
                id: target,
                kind: "missing_document",
                label: target,
                source: "",
                properties: Json::empty_object(),
              })
            }
            let props : Map[String, Json] = {
              "label": Json::string(label),
              "line": Json::number(line_number.to_double()),
            }
            edges.push({
              id: source + ":ref:" + link_number.to_string(),
              from: source,
              to: target,
              kind: "references",
              source: source + ":" + line_number.to_string(),
              properties: Json::object(props),
            })
            link_number = link_number + 1
          }
        }
      }
    }
  }
  Ok({ nodes, edges, })
}

///|
/// Decode the `{path, content}[]` payload produced by the CLI's directory
/// reader and feed it through the same pure importer as library callers.
pub fn markdown_graph_json(text : String) -> Result[Graph, String] {
  let value = @json.parse(text) catch {
    error => return Err("invalid Markdown file list: " + error.to_string())
  }
  let files : Array[MarkdownFile] = @json.from_json(value) catch {
    error => return Err("invalid Markdown file list: " + error.to_string())
  }
  markdown_graph(files)
}
