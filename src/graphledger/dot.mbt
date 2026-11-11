///|
fn dot_quote(value : String) -> String {
  let mut result = "\""
  for c in value {
    match c {
      '\\' => result = result + "\\\\"
      '"' => result = result + "\\\""
      '\n' => result = result + "\\n"
      '\r' => result = result + "\\r"
      _ => result = result + c.to_string()
    }
  }
  result + "\""
}

///|
/// Render a canonical graph as Graphviz DOT.
pub fn graph_dot(graph : Graph) -> String {
  let graph = canonical_graph(graph)
  let out = StringBuilder()
  out.write_string("digraph G {\n")
  for node in graph.nodes {
    out.write_string(
      "  " +
      dot_quote(node.id) +
      " [label=" +
      dot_quote(node.label) +
      "]" +
      ";\n",
    )
  }
  for edge in graph.edges {
    out.write_string(
      "  " +
      dot_quote(edge.from) +
      " -> " +
      dot_quote(edge.to) +
      " [id=" +
      dot_quote(edge.id) +
      ", label=" +
      dot_quote(edge.kind) +
      " ];\n",
    )
  }
  out.write_string("}\n")
  out.to_string()
}
