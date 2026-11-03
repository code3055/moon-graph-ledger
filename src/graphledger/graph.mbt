///|
/// A node in the property graph. `properties` is retained as JSON so importers
/// can preserve domain-specific fields without imposing a schema.
pub(all) struct Node {
  id : String
  kind : String
  label : String
  source : String
  properties : Json
} derive(ToJson)

///|
pub extend Node with ToJson::{to_json}

///|
/// A directed, typed edge between two nodes.
pub(all) struct Edge {
  id : String
  from : String
  to : String
  kind : String
  source : String
  properties : Json
} derive(ToJson)

///|
pub extend Edge with ToJson::{to_json}

///|
/// GraphLedger's portable in-memory graph representation.
pub(all) struct Graph {
  nodes : Array[Node]
  edges : Array[Edge]
} derive(ToJson)

///|
pub extend Graph with ToJson::{to_json}

///|
fn field_string(
  obj : Map[String, Json],
  key : String,
  fallback : String,
) -> String {
  match obj.get(key) {
    Some(Json::String(value)) => value
    _ => fallback
  }
}

///|
fn field_json(obj : Map[String, Json], key : String) -> Json {
  obj.get(key).unwrap_or(Json::empty_object())
}

///|
fn parse_node(value : Json, index : Int) -> Result[Node, String] {
  match value {
    Json::Object(obj) => {
      if validate_fields(obj, ["id", "kind", "label", "source"]) is Some(e) {
        return Err(e)
      }
      let id = field_string(obj, "id", "")
      if id == "" {
        return Err("nodes[" + index.to_string() + "] requires a non-empty id")
      }
      Ok({
        id,
        kind: field_string(obj, "kind", "node"),
        label: field_string(obj, "label", id),
        source: field_string(obj, "source", ""),
        properties: field_json(obj, "properties"),
      })
    }
    _ => Err("nodes[" + index.to_string() + "] must be an object")
  }
}

///|
fn parse_edge(value : Json, index : Int) -> Result[Edge, String] {
  match value {
    Json::Object(obj) => {
      if validate_fields(obj, ["id", "from", "to", "kind", "source"]) is Some(e) {
        return Err(e)
      }
      let from = field_string(obj, "from", "")
      let to = field_string(obj, "to", "")
      if from == "" || to == "" {
        return Err(
          "edges[" + index.to_string() + "] requires non-empty from and to",
        )
      }
      let kind = field_string(obj, "kind", "edge")
      let id = field_string(obj, "id", Json([from, to, kind]).stringify())
      if id == "" {
        return Err("edge id cannot be empty")
      }
      Ok({
        id,
        from,
        to,
        kind,
        source: field_string(obj, "source", ""),
        properties: field_json(obj, "properties"),
      })
    }
    _ => Err("edges[" + index.to_string() + "] must be an object")
  }
}

///|
/// Parse a JSON graph document with `nodes` and `edges` arrays and validate
/// identifiers and references before returning it.
pub fn parse_graph(text : String) -> Result[Graph, String] {
  let root = @json.parse(text.trim(chars=" \t\r\n\u{FEFF}")) catch {
    error => return Err("invalid JSON: " + error.to_string())
  }
  match root {
    Json::Object(obj) => {
      let raw_nodes = match obj.get("nodes") {
        Some(Json::Array(values)) => values
        _ => return Err("graph requires a nodes array")
      }
      let raw_edges = match obj.get("edges") {
        Some(Json::Array(values)) => values
        _ => return Err("graph requires an edges array")
      }
      let nodes : Array[Node] = []
      let node_ids : Map[String, Bool] = Map([])
      for i = 0; i < raw_nodes.length(); i = i + 1 {
        let node = match parse_node(raw_nodes[i], i) {
          Ok(node) => node
          Err(error) => return Err(error)
        }
        if node_ids.contains(node.id) {
          return Err("duplicate node id: " + node.id)
        }
        node_ids[node.id] = true
        nodes.push(node)
      }
      let edges : Array[Edge] = []
      let edge_ids : Map[String, Bool] = Map([])
      for i = 0; i < raw_edges.length(); i = i + 1 {
        let edge = match parse_edge(raw_edges[i], i) {
          Ok(edge) => edge
          Err(error) => return Err(error)
        }
        if edge_ids.contains(edge.id) {
          return Err("duplicate edge id: " + edge.id)
        }
        if !node_ids.contains(edge.from) {
          return Err(
            "edge " + edge.id + " references missing source node " + edge.from,
          )
        }
        if !node_ids.contains(edge.to) {
          return Err(
            "edge " + edge.id + " references missing target node " + edge.to,
          )
        }
        edge_ids[edge.id] = true
        edges.push(edge)
      }
      Ok({ nodes, edges, })
    }
    _ => Err("graph document must be a JSON object")
  }
}

///|
/// Parse a JSON snapshot previously emitted by GraphLedger.
pub fn parse_snapshot(text : String) -> Result[Graph, String] {
  parse_graph(text)
}

///|
/// Return a stable, compact JSON representation of a graph.
pub fn graph_json(graph : Graph) -> String {
  canonical_json(@json.to_json(canonical_graph(graph))).stringify(indent=2)
}

///|
/// Render a node as JSON for semantic comparisons and deterministic hashing.
fn node_json(node : Node) -> String {
  canonical_json(@json.to_json(node)).stringify()
}

///|
fn edge_json(edge : Edge) -> String {
  canonical_json(@json.to_json(edge)).stringify()
}

///|
/// Compare strings by Unicode scalar value, independent of locale.
fn string_before(left : String, right : String) -> Bool {
  let a = left.iter().to_array()
  let b = right.iter().to_array()
  let limit = if a.length() < b.length() { a.length() } else { b.length() }
  for i = 0; i < limit; i = i + 1 {
    if a[i] != b[i] {
      return a[i] < b[i]
    }
  }
  a.length() < b.length()
}

///|
/// Canonicalize record order before hashing or emitting a baseline snapshot.
pub fn canonical_graph(graph : Graph) -> Graph {
  let nodes = graph.nodes.copy()
  let edges = graph.edges.copy()
  nodes.sort_by_key(n => n.id)
  edges.sort_by_key(e => e.id)
  { nodes, edges, }
}

///|
/// Deterministic, non-cryptographic graph fingerprint. It is intended for CI
/// regression identity, not for security or adversarial integrity checks.
pub fn fingerprint(graph : Graph) -> String {
  let sorted = canonical_graph(graph)
  let text = canonical_json(@json.to_json(sorted)).stringify()
  let mut a = 104729
  let mut b = 130363
  for c in text {
    let x = c.to_int()
    a = (a * 31 + x) % 1000003
    b = (b * 37 + x) % 1000033
  }
  "mg-" + a.to_string() + "-" + b.to_string()
}

///|
/// Return a node by ID, if present.
pub fn find_node(graph : Graph, id : String) -> Node? {
  for node in graph.nodes {
    if node.id == id {
      return Some(node)
    }
  }
  None
}

///|
/// Return incoming and outgoing edge records for one node.
pub fn incident_edges(graph : Graph, id : String) -> (Array[Edge], Array[Edge]) {
  let incoming : Array[Edge] = []
  let outgoing : Array[Edge] = []
  for edge in graph.edges {
    if edge.from == id {
      outgoing.push(edge)
    }
    if edge.to == id {
      incoming.push(edge)
    }
  }
  (incoming, outgoing)
}

///|
/// A graph summary used by reports and CI output.
pub(all) struct GraphStats {
  node_count : Int
  edge_count : Int
  isolated_node_count : Int
  max_out_degree : Int
  weak_component_count : Int
  cyclic : Bool
  strong_component_count : Int
} derive(ToJson)

///|
pub extend GraphStats with ToJson::{to_json}

///|
/// A compact, explainable finding. `witness` names the nodes or edges that
/// justify the result and is deliberately stable in output order.
pub(all) struct Finding {
  rule : String
  severity : String
  message : String
  witness : Array[String]
} derive(ToJson)

///|
pub extend Finding with ToJson::{to_json}

///|
pub(all) struct AuditReport {
  tool : String
  fingerprint : String
  stats : GraphStats
  findings : Array[Finding]
} derive(ToJson)

///|
pub extend AuditReport with ToJson::{to_json}

///|
pub(all) struct RuleSet {
  acyclic : Bool
  no_isolated_nodes : Bool
  no_missing_targets : Bool
  max_out_degree : Int
  required_root : String
} derive(ToJson)

///|
pub extend RuleSet with ToJson::{to_json}

///|
pub fn default_rules() -> RuleSet {
  {
    acyclic: true,
    no_isolated_nodes: false,
    no_missing_targets: false,
    max_out_degree: 0,
    required_root: "",
  }
}

///|
pub fn parse_rules(text : String) -> Result[RuleSet, String] {
  let value = @json.parse(text) catch {
    error => return Err("invalid rules JSON: " + error.to_string())
  }
  match value {
    Json::Object(obj) => {
      for key, value in obj {
        match key {
          "acyclic" | "no_isolated_nodes" | "no_missing_targets" =>
            match value {
              Json::True | Json::False => ()
              _ => return Err(key + " must be boolean")
            }
          "max_out_degree" =>
            match value {
              Json::Number(n, ..) => {
                if !(n >= 0.0 && n <= 2147483647.0) {
                  return Err("max_out_degree must be a nonnegative Int")
                }
                if n.to_int().to_double() != n {
                  return Err("max_out_degree must be an integer")
                }
              }
              _ => return Err("max_out_degree must be an integer")
            }
          "required_root" =>
            match value {
              Json::String(_) => ()
              _ => return Err("required_root must be a string")
            }
          _ => return Err("unknown rule: " + key)
        }
      }
      let acyclic = match obj.get("acyclic") {
        Some(Json::False) => false
        _ => true
      }
      let no_isolated_nodes = match obj.get("no_isolated_nodes") {
        Some(Json::True) => true
        _ => false
      }
      let no_missing_targets = match obj.get("no_missing_targets") {
        Some(Json::True) => true
        _ => false
      }
      let max_out_degree = match obj.get("max_out_degree") {
        Some(Json::Number(n, ..)) if n >= 0.0 => n.to_int()
        _ => 0
      }
      let required_root = field_string(obj, "required_root", "")
      Ok({
        acyclic,
        no_isolated_nodes,
        no_missing_targets,
        max_out_degree,
        required_root,
      })
    }
    _ => Err("rules must be a JSON object")
  }
}

///|
fn degrees(graph : Graph) -> (Map[String, Int], Map[String, Int]) {
  let incoming : Map[String, Int] = Map([])
  let outgoing : Map[String, Int] = Map([])
  for node in graph.nodes {
    incoming[node.id] = 0
    outgoing[node.id] = 0
  }
  for edge in graph.edges {
    incoming[edge.to] = incoming.get(edge.to).unwrap_or(0) + 1
    outgoing[edge.from] = outgoing.get(edge.from).unwrap_or(0) + 1
  }
  (incoming, outgoing)
}

///|
fn topological_remainder(graph : Graph) -> Array[String] {
  let indegree : Map[String, Int] = Map([])
  let adjacency : Map[String, Array[String]] = Map([])
  for node in graph.nodes {
    indegree[node.id] = 0
    adjacency[node.id] = []
  }
  for edge in graph.edges {
    indegree[edge.to] = indegree.get(edge.to).unwrap_or(0) + 1
    let neighbors = adjacency.get(edge.from).unwrap_or([])
    neighbors.push(edge.to)
    adjacency[edge.from] = neighbors
  }
  let queue : Array[String] = []
  for node in graph.nodes {
    if indegree.get(node.id).unwrap_or(0) == 0 {
      queue.push(node.id)
    }
  }
  let mut cursor = 0
  while cursor < queue.length() {
    let current = queue[cursor]
    cursor = cursor + 1
    for neighbor in adjacency.get(current).unwrap_or([]) {
      let remaining = indegree.get(neighbor).unwrap_or(0) - 1
      indegree[neighbor] = remaining
      if remaining == 0 {
        queue.push(neighbor)
      }
    }
  }
  let result : Array[String] = []
  for node in graph.nodes {
    if indegree.get(node.id).unwrap_or(0) > 0 {
      result.push(node.id)
    }
  }
  result
}

///|
fn weak_components(graph : Graph) -> Int {
  let adjacency : Map[String, Array[String]] = Map([])
  for node in graph.nodes {
    adjacency[node.id] = []
  }
  for edge in graph.edges {
    let left = adjacency.get(edge.from).unwrap_or([])
    left.push(edge.to)
    adjacency[edge.from] = left
    let right = adjacency.get(edge.to).unwrap_or([])
    right.push(edge.from)
    adjacency[edge.to] = right
  }
  let visited : Map[String, Bool] = Map([])
  let mut count = 0
  for node in graph.nodes {
    if !visited.contains(node.id) {
      count = count + 1
      let queue : Array[String] = [node.id]
      visited[node.id] = true
      let mut cursor = 0
      while cursor < queue.length() {
        let current = queue[cursor]
        cursor = cursor + 1
        for neighbor in adjacency.get(current).unwrap_or([]) {
          if !visited.contains(neighbor) {
            visited[neighbor] = true
            queue.push(neighbor)
          }
        }
      }
    }
  }
  count
}

///|
pub fn graph_stats(graph : Graph) -> GraphStats {
  let (incoming, outgoing) = degrees(graph)
  let mut isolated = 0
  let mut max_out = 0
  for node in graph.nodes {
    let out_count = outgoing.get(node.id).unwrap_or(0)
    if out_count > max_out {
      max_out = out_count
    }
    if out_count == 0 && incoming.get(node.id).unwrap_or(0) == 0 {
      isolated = isolated + 1
    }
  }
  let remainder = topological_remainder(graph)
  {
    node_count: graph.nodes.length(),
    edge_count: graph.edges.length(),
    isolated_node_count: isolated,
    max_out_degree: max_out,
    weak_component_count: weak_components(graph),
    cyclic: remainder.length() > 0,
    strong_component_count: strong_components(graph).length(),
  }
}

///|
pub fn audit(graph : Graph, rules : RuleSet) -> AuditReport {
  let graph = canonical_graph(graph)
  let stats = graph_stats(graph)
  let findings : Array[Finding] = []
  if rules.acyclic && stats.cyclic {
    findings.push({
      rule: "acyclic",
      severity: "error",
      message: "directed cycle detected; witness is a closed path following directed edges",
      witness: cycle_witness(graph),
    })
  }
  if rules.no_isolated_nodes && stats.isolated_node_count > 0 {
    let (incoming, outgoing) = degrees(graph)
    let isolated : Array[String] = []
    for node in graph.nodes {
      if incoming.get(node.id).unwrap_or(0) == 0 &&
        outgoing.get(node.id).unwrap_or(0) == 0 {
        isolated.push(node.id)
      }
    }
    findings.push({
      rule: "no_isolated_nodes",
      severity: "warning",
      message: "graph contains nodes with no incident edges",
      witness: isolated,
    })
  }
  if rules.no_missing_targets {
    let missing : Array[String] = []
    for node in graph.nodes {
      if node.kind == "missing_document" {
        missing.push(node.id)
      }
    }
    if missing.length() > 0 {
      findings.push({
        rule: "no_missing_targets",
        severity: "error",
        message: "internal document links point to paths not present in the indexed corpus",
        witness: missing,
      })
    }
  }
  if rules.max_out_degree > 0 && stats.max_out_degree > rules.max_out_degree {
    let (_, outgoing) = degrees(graph)
    let offenders : Array[String] = []
    for node in graph.nodes {
      if outgoing.get(node.id).unwrap_or(0) > rules.max_out_degree {
        offenders.push(node.id)
      }
    }
    findings.push({
      rule: "max_out_degree",
      severity: "warning",
      message: "one or more nodes exceed max_out_degree=" +
      rules.max_out_degree.to_string(),
      witness: offenders,
    })
  }
  if rules.required_root != "" && find_node(graph, rules.required_root) is None {
    findings.push({
      rule: "required_root",
      severity: "error",
      message: "required root node is missing: " + rules.required_root,
      witness: [rules.required_root],
    })
  }
  if rules.required_root != "" &&
    find_node(graph, rules.required_root) is Some(_) {
    match impact(graph, rules.required_root, "downstream") {
      Ok(result) => {
        let reached : Map[String, Bool] = Map([])
        reached[rules.required_root] = true
        for path in result.paths {
          reached[path.node] = true
        }
        let not_reached = graph.nodes
          .filter(n => !reached.contains(n.id))
          .map(n => n.id)
        if not_reached.length() > 0 {
          findings.push({
            rule: "required_root",
            severity: "error",
            message: "nodes unreachable from required_root",
            witness: not_reached,
          })
        }
      }
      Err(_) => ()
    }
  }
  {
    tool: "MoonGraph Ledger",
    fingerprint: fingerprint(graph),
    stats,
    findings,
  }
}

///|
pub(all) struct GraphDelta {
  base_fingerprint : String
  head_fingerprint : String
  added_nodes : Array[String]
  removed_nodes : Array[String]
  changed_nodes : Array[String]
  added_edges : Array[String]
  removed_edges : Array[String]
  changed_edge_count : Int
  changed_edges : Array[String]
} derive(ToJson)

///|
pub extend GraphDelta with ToJson::{to_json}

///|
pub fn diff(base : Graph, head : Graph) -> GraphDelta {
  let base = canonical_graph(base)
  let head = canonical_graph(head)
  let before_nodes : Map[String, Node] = Map([])
  let after_nodes : Map[String, Node] = Map([])
  let before_edges : Map[String, Edge] = Map([])
  let after_edges : Map[String, Edge] = Map([])
  for n in base.nodes {
    before_nodes[n.id] = n
  }
  for n in head.nodes {
    after_nodes[n.id] = n
  }
  for e in base.edges {
    before_edges[e.id] = e
  }
  for e in head.edges {
    after_edges[e.id] = e
  }
  let added_nodes : Array[String] = []
  let removed_nodes : Array[String] = []
  let changed_nodes : Array[String] = []
  let added_edges : Array[String] = []
  let removed_edges : Array[String] = []
  let changed_edges : Array[String] = []
  for node in head.nodes {
    match before_nodes.get(node.id) {
      None => added_nodes.push(node.id)
      Some(old) =>
        if node_json(old) != node_json(node) {
          changed_nodes.push(node.id)
        }
    }
  }
  for node in base.nodes {
    if !after_nodes.contains(node.id) {
      removed_nodes.push(node.id)
    }
  }
  for edge in head.edges {
    match before_edges.get(edge.id) {
      None => added_edges.push(edge.id)
      Some(old) =>
        if edge_json(old) != edge_json(edge) {
          changed_edges.push(edge.id)
        }
    }
  }
  for edge in base.edges {
    if !after_edges.contains(edge.id) {
      removed_edges.push(edge.id)
    }
  }
  {
    base_fingerprint: fingerprint(base),
    head_fingerprint: fingerprint(head),
    added_nodes,
    removed_nodes,
    changed_nodes,
    added_edges,
    removed_edges,
    changed_edge_count: changed_edges.length(),
    changed_edges,
  }
}

///|
pub(all) struct ExplainNode {
  node : Node
  incoming : Array[Edge]
  outgoing : Array[Edge]
  fingerprint : String
} derive(ToJson)

///|
pub extend ExplainNode with ToJson::{to_json}

///|
pub fn explain_node(graph : Graph, id : String) -> Result[ExplainNode, String] {
  let graph = canonical_graph(graph)
  match find_node(graph, id) {
    None => Err("node not found: " + id)
    Some(node) => {
      let (incoming, outgoing) = incident_edges(graph, id)
      Ok({ node, incoming, outgoing, fingerprint: fingerprint(graph), })
    }
  }
}

///|
pub(all) struct ImpactPath {
  node : String
  distance : Int
  path : Array[String]
} derive(ToJson)

///|
pub extend ImpactPath with ToJson::{to_json}

///|
pub(all) struct ImpactReport {
  root : String
  direction : String
  reachable_count : Int
  paths : Array[ImpactPath]
  fingerprint : String
} derive(ToJson)

///|
pub extend ImpactReport with ToJson::{to_json}

///|
fn sort_strings(values : Array[String]) -> Unit {
  for i = 1; i < values.length(); i = i + 1 {
    let value = values[i]
    let mut j = i
    while j > 0 && string_before(value, values[j - 1]) {
      values[j] = values[j - 1]
      j = j - 1
    }
    values[j] = value
  }
}

///|
/// Return all nodes reachable from `root` and one deterministic shortest
/// witness path for each result. Downstream follows edge direction; upstream
/// follows incoming edges in reverse.
pub fn impact(
  graph : Graph,
  root : String,
  direction : String,
) -> Result[ImpactReport, String] {
  if find_node(graph, root) is None {
    return Err("node not found: " + root)
  }
  if direction != "downstream" && direction != "upstream" {
    return Err("direction must be downstream or upstream")
  }
  let adjacency : Map[String, Array[String]] = Map([])
  for node in graph.nodes {
    adjacency[node.id] = []
  }
  for edge in graph.edges {
    let source = if direction == "downstream" { edge.from } else { edge.to }
    let target = if direction == "downstream" { edge.to } else { edge.from }
    let neighbors = adjacency.get(source).unwrap_or([])
    neighbors.push(target)
    adjacency[source] = neighbors
  }
  for node in graph.nodes {
    let neighbors = adjacency.get(node.id).unwrap_or([])
    sort_strings(neighbors)
    adjacency[node.id] = neighbors
  }
  let parent : Map[String, String] = Map([])
  let distance : Map[String, Int] = Map([])
  let queue : Array[String] = [root]
  distance[root] = 0
  let mut cursor = 0
  while cursor < queue.length() {
    let current = queue[cursor]
    cursor = cursor + 1
    for neighbor in adjacency.get(current).unwrap_or([]) {
      if !distance.contains(neighbor) {
        distance[neighbor] = distance.get(current).unwrap_or(0) + 1
        parent[neighbor] = current
        queue.push(neighbor)
      }
    }
  }
  let paths : Array[ImpactPath] = []
  for node in queue {
    if node == root {
      continue
    }
    let reversed : Array[String] = [node]
    let mut current = node
    while current != root {
      current = parent.get(current).unwrap_or(root)
      reversed.push(current)
    }
    let path : Array[String] = []
    let mut index = reversed.length() - 1
    while index >= 0 {
      path.push(reversed[index])
      index = index - 1
    }
    paths.push({ node, distance: distance.get(node).unwrap_or(0), path, })
  }
  // Sort records with the same stable node-ID key.
  for i = 1; i < paths.length(); i = i + 1 {
    let value = paths[i]
    let mut j = i
    while j > 0 && string_before(value.node, paths[j - 1].node) {
      paths[j] = paths[j - 1]
      j = j - 1
    }
    paths[j] = value
  }
  Ok({
    root,
    direction,
    reachable_count: paths.length(),
    paths,
    fingerprint: fingerprint(graph),
  })
}

///|
pub fn[T : ToJson] report_json(value : T) -> String {
  @json.to_json(value).stringify(indent=2)
}

///|
// Normalize object order and numeric representation recursively. Array order
// remains semantic. Parsing limits bound the nesting depth.
fn canonical_json(value : Json) -> Json {
  match value {
    Json::Object(obj) => {
      let keys = obj.keys().to_array()
      keys.sort()
      let result : Map[String, Json] = Map([])
      for key in keys {
        result[key] = canonical_json(obj.get(key).unwrap())
      }
      Json::object(result)
    }
    Json::Array(items) => Json::array(items.map(canonical_json))
    Json::Number(n, ..) => Json::number(if n == 0.0 { 0.0 } else { n })
    _ => value
  }
}
