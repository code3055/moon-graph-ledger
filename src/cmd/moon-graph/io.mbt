///|
// Portable I/O adapter for native and wasm targets. The JavaScript target uses
// the higher-fidelity Node FFI in main.mbt (realpath de-duplication and fsync +
// exclusive hard-link publication); these implementations intentionally rely on
// the portable moonbitlang/x layer, which trades those guarantees for target
// independence. See docs/DESIGN.md for the exact differences.

///|
#cfg(not(target="js"))
fn read_file(path : String) -> String? {
  Some(@fs.read_file_to_string(path)) catch {
    _ => None
  }
}

///|
#cfg(not(target="js"))
fn write_file(path : String, content : String) -> Bool {
  try {
    @fs.write_string_to_file(path, content)
    true
  } catch {
    _ => false
  }
}

///|
#cfg(not(target="js"))
fn set_exit_code(code : Int) -> Unit {
  if code != 0 {
    @sys.exit(code)
  }
}

///|
#cfg(not(target="js"))
struct MarkdownInput {
  path : String
  content : String
} derive(ToJson)

///|
#cfg(not(target="js"))
fn join_path(parent : String, child : String) -> String {
  if parent == "" {
    child
  } else {
    @path.Path(parent).join(@path.Path(child)).to_string()
  }
}

///|
#cfg(not(target="js"))
fn markdown_suffix(name : String) -> Bool {
  name.length() >= 3 &&
  (
    name[name.length() - 3:] == ".md" ||
    (name.length() >= 9 && name[name.length() - 9:] == ".markdown")
  )
}

///|
#cfg(not(target="js"))
fn collect_markdown(
  directory : String,
  relative : String,
  files : Array[MarkdownInput],
) -> Result[Unit, String] {
  let entries = @fs.read_dir(directory).to_owned() catch {
    _ => return Err("cannot read directory: " + directory)
  }
  entries.sort()
  for name in entries {
    let full = join_path(directory, name)
    let child = join_path(relative, name)
    let is_directory = @fs.is_dir(full) catch {
      _ => return Err("cannot inspect path: " + full)
    }
    if is_directory {
      match collect_markdown(full, child, files) {
        Ok(_) => ()
        Err(error) => return Err(error)
      }
    } else if markdown_suffix(name) {
      let content = match read_file(full) {
        Some(content) => content
        None => return Err("cannot read Markdown file: " + full)
      }
      files.push({ path: child, content, })
    }
  }
  Ok(())
}

///|
#cfg(not(target="js"))
fn read_markdown_tree(path : String) -> String? {
  let files : Array[MarkdownInput] = []
  match collect_markdown(path, "", files) {
    Err(_) => None
    Ok(_) => Some(@json.to_json(files).stringify())
  }
}

///|
#cfg(not(target="js"))
fn distinct_paths(input : String, output : String) -> Bool {
  input != output && output != ""
}

///|
#cfg(not(target="js"))
fn persist_snapshot(root : String, key : String, content : String) -> String? {
  let snapshots = join_path(root, "snapshots")
  try {
    if !@fs.path_exists(root) {
      @fs.create_dir(root)
    }
    if !@fs.path_exists(snapshots) {
      @fs.create_dir(snapshots)
    }
    let destination = join_path(snapshots, key + ".json")
    if @fs.path_exists(destination) {
      if @fs.read_file_to_string(destination) == content {
        Some(destination)
      } else {
        None
      }
    } else {
      @fs.write_string_to_file(destination, content)
      Some(destination)
    }
  } catch {
    _ => None
  }
}

///|
// Node injects [node, script] before user arguments; native and WASI hosts
// inject only the program name. Normalise both to the user arguments only.
#cfg(target="js")
fn user_args() -> Array[String] {
  let runtime_args = @env.args()
  let args : Array[String] = []
  let start = if runtime_args.length() >= 2 { 2 } else { 0 }
  for i = start; i < runtime_args.length(); i = i + 1 {
    args.push(runtime_args[i])
  }
  args
}

///|
#cfg(not(target="js"))
fn user_args() -> Array[String] {
  let runtime_args = @env.args()
  let args : Array[String] = []
  let start = if runtime_args.length() >= 1 { 1 } else { 0 }
  for i = start; i < runtime_args.length(); i = i + 1 {
    args.push(runtime_args[i])
  }
  args
}
