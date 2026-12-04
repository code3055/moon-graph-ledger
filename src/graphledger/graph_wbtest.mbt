///|
test "graph import validates references and computes structural metrics" {
  let graph = match
    parse_graph(
      "{\"nodes\":[{\"id\":\"a\"},{\"id\":\"b\"},{\"id\":\"solo\"}],\"edges\":[{\"id\":\"ab\",\"from\":\"a\",\"to\":\"b\"}]}",
    ) {
    Ok(graph) => graph
    Err(error) => fail(error)
  }
  let stats = graph_stats(graph)
  assert_eq(stats.node_count, 3)
  assert_eq(stats.edge_count, 1)
  assert_eq(stats.isolated_node_count, 1)
  assert_eq(stats.weak_component_count, 2)
  assert_false(stats.cyclic)
  match
    parse_graph(
      "{\"nodes\":[{\"id\":\"a\"}],\"edges\":[{\"from\":\"a\",\"to\":\"missing\"}]}",
    ) {
    Err(message) => assert_true(message.contains("missing target node"))
    Ok(_) => fail("dangling edge accepted")
  }
}

///|
test "audit cycle witness and diff output are deterministic" {
  let base = match
    parse_graph(
      "{\"nodes\":[{\"id\":\"a\"},{\"id\":\"b\"}],\"edges\":[{\"id\":\"ab\",\"from\":\"a\",\"to\":\"b\"}]}",
    ) {
    Ok(graph) => graph
    Err(error) => fail(error)
  }
  let head = match
    parse_graph(
      "{\"nodes\":[{\"id\":\"b\"},{\"id\":\"a\"},{\"id\":\"c\"}],\"edges\":[{\"id\":\"ab\",\"from\":\"a\",\"to\":\"b\"},{\"id\":\"ba\",\"from\":\"b\",\"to\":\"a\"}]}",
    ) {
    Ok(graph) => graph
    Err(error) => fail(error)
  }
  assert_eq(fingerprint(base), fingerprint(canonical_graph(base)))
  let report = audit(head, default_rules())
  assert_eq(report.findings.length(), 1)
  assert_eq(report.findings[0].rule, "acyclic")
  assert_true(report.findings[0].witness.contains("a"))
  let delta = diff(base, head)
  assert_eq(delta.added_nodes, ["c"])
  assert_eq(delta.added_edges, ["ba"])
}

///|
test "Markdown graph records valid and missing internal links with provenance" {
  let graph = match
    markdown_graph([
      {
        path: "docs/index.md",
        content: "# Index\n[Install](install.md#setup)\n[Missing](gone.md)\n[Web](https://example.com)",
      },
      { path: "docs/install.md", content: "# Install", },
    ]) {
    Ok(graph) => graph
    Err(error) => fail(error)
  }
  assert_eq(graph.nodes.length(), 3)
  assert_eq(graph.edges.length(), 2)
  assert_true(find_node(graph, "docs/gone.md") is Some(_))
  let rules : RuleSet = {
    acyclic: true,
    no_isolated_nodes: false,
    no_missing_targets: true,
    max_out_degree: 0,
    required_root: "docs/index.md",
  }
  let report = audit(graph, rules)
  assert_eq(report.findings[0].rule, "no_missing_targets")
  assert_eq(report.findings[0].witness, ["docs/gone.md"])
}

///|
test "impact returns deterministic shortest paths" {
  let graph = match
    parse_graph(
      "{\"nodes\":[{\"id\":\"a\"},{\"id\":\"b\"},{\"id\":\"c\"}],\"edges\":[{\"id\":\"ab\",\"from\":\"a\",\"to\":\"b\"},{\"id\":\"bc\",\"from\":\"b\",\"to\":\"c\"}]}",
    ) {
    Ok(graph) => graph
    Err(error) => fail(error)
  }
  let result = match impact(graph, "a", "downstream") {
    Ok(value) => value
    Err(error) => fail(error)
  }
  assert_eq(result.reachable_count, 2)
  assert_eq(result.paths[1].node, "c")
  assert_eq(result.paths[1].path, ["a", "b", "c"])
}

///|
fn fixture(text : String) -> Graph raise {
  match parse_graph(text) {
    Ok(g) => g
    Err(e) => fail(e)
  }
}

///|
test "semantic snapshots ignore record and nested object key order" {
  let a = fixture(
    "{\"nodes\":[{\"id\":\"a\",\"properties\":{\"x\":1,\"y\":{\"b\":2,\"a\":1}}},{\"id\":\"b\"}],\"edges\":[]}",
  )
  let b = fixture(
    "{\"nodes\":[{\"id\":\"b\"},{\"id\":\"a\",\"properties\":{\"y\":{\"a\":1,\"b\":2},\"x\":1.0}}],\"edges\":[]}",
  )
  assert_eq(fingerprint(a), fingerprint(b))
  assert_eq(graph_json(a), graph_json(b))
  assert_eq(diff(a, b).changed_nodes.length(), 0)
  let rules = { ..default_rules(), no_isolated_nodes: true, }
  assert_eq(report_json(audit(a, rules)), report_json(audit(b, rules)))
}

///|
test "invalid rule values cannot silently disable gates" {
  for
    text in [
      "{\"acyclic\":\"false\"}", "{\"max_out_degree\":-1}", "{\"max_out_degree\":1.5}",
      "{\"max_out_degree\":1e100}", "{\"acyclci\":true}",
    ] {
    assert_true(parse_rules(text) is Err(_))
  }
}

///|
test "cycle proof excludes downstream tails and SCC matches reachability oracle" {
  // Exhaust every directed graph on three nodes, including self-loops.
  for mask = 0; mask < 512; mask = mask + 1 {
    let ids = ["a", "b", "c"]
    let nodes = ids.map(id => Node::{
      id,
      kind: "node",
      label: id,
      source: "",
      properties: Json::empty_object(),
    })
    let edges : Array[Edge] = []
    let reach = Array::makei(3, _ => Array::make(3, false))
    for i = 0; i < 3; i = i + 1 {
      for j = 0; j < 3; j = j + 1 {
        if (mask & (1 << (i * 3 + j))) != 0 {
          reach[i][j] = true
          edges.push({
            id: ids[i] + ids[j],
            from: ids[i],
            to: ids[j],
            kind: "edge",
            source: "",
            properties: Json::empty_object(),
          })
        }
      }
    }
    for k = 0; k < 3; k = k + 1 {
      for i = 0; i < 3; i = i + 1 {
        for j = 0; j < 3; j = j + 1 {
          reach[i][j] = reach[i][j] || (reach[i][k] && reach[k][j])
        }
      }
    }
    let graph = { nodes, edges, }
    let components = strong_components(graph)
    for i = 0; i < 3; i = i + 1 {
      for j = 0; j < 3; j = j + 1 {
        let together = components.any(c => {
          c.contains(ids[i]) && c.contains(ids[j])
        })
        assert_eq(together, i == j || (reach[i][j] && reach[j][i]))
      }
    }
    let cycle = cycle_witness(graph)
    assert_eq(cycle.length() > 0, reach[0][0] || reach[1][1] || reach[2][2])
    if cycle.length() > 0 {
      assert_eq(cycle[0], cycle[cycle.length() - 1])
      for i = 1; i < cycle.length(); i = i + 1 {
        assert_true(edges.any(e => e.from == cycle[i - 1] && e.to == cycle[i]))
      }
    }
  }
}

///|
test "JSONL forward references and malformed records" {
  let text = "{\"type\":\"edge\",\"from\":\"a\",\"to\":\"b\"}\n{\"type\":\"node\",\"id\":\"b\"}\n{\"type\":\"node\",\"id\":\"a\"}"
  match parse_jsonl(text) {
    Ok(g) => assert_eq(g.edges.length(), 1)
    Err(e) => fail(e)
  }
  assert_true(parse_jsonl("\n{\"type\":\"bad\"}") is Err(_))
  assert_true(parse_jsonl("{broken") is Err(_))
  assert_true(
    parse_graph(
      "{\"nodes\":[{\"id\":\"a\",\"properties\":false}],\"edges\":[]}",
    )
    is Err(_),
  )
  assert_true(
    parse_graph("{\"nodes\":[{\"id\":\"a\",\"label\":3}],\"edges\":[]}")
    is Err(_),
  )
}

///|
test "required root checks reachability not only existence" {
  let g = fixture("{\"nodes\":[{\"id\":\"a\"},{\"id\":\"b\"}],\"edges\":[]}")
  let result = audit(g, { ..default_rules(), required_root: "a", })
  assert_eq(result.findings.length(), 1)
  assert_eq(result.findings[0].witness, ["b"])
}

///|
test "typed graph query returns stable induced subgraphs" {
  let graph = fixture(
    "{\"nodes\":[{\"id\":\"pkg/a\",\"kind\":\"package\",\"label\":\"core alpha\"},{\"id\":\"pkg/b\",\"kind\":\"package\",\"label\":\"core beta\"},{\"id\":\"doc/a\",\"kind\":\"document\",\"label\":\"core guide\"}],\"edges\":[{\"id\":\"ab\",\"from\":\"pkg/a\",\"to\":\"pkg/b\",\"kind\":\"depends\"},{\"id\":\"ad\",\"from\":\"pkg/a\",\"to\":\"doc/a\",\"kind\":\"documents\"}]}",
  )
  let found = match
    query_graph(graph, {
      node_kind: "package",
      id_prefix: "pkg/",
      label_contains: "core",
      edge_kind: "depends",
      limit: 2,
    }) {
    Ok(value) => value
    Err(error) => fail(error)
  }
  assert_eq(found.nodes.map(n => n.id), ["pkg/a", "pkg/b"])
  assert_eq(found.edges.map(e => e.id), ["ab"])
  assert_true(query_graph(graph, { ..empty_query(), limit: -1, }) is Err(_))
}

///|
test "impact delta explains newly reachable nodes and root removal" {
  let before = fixture(
    "{\"nodes\":[{\"id\":\"root\"},{\"id\":\"a\"},{\"id\":\"b\"}],\"edges\":[{\"id\":\"ra\",\"from\":\"root\",\"to\":\"a\"}]}",
  )
  let after = fixture(
    "{\"nodes\":[{\"id\":\"root\"},{\"id\":\"a\"},{\"id\":\"b\"}],\"edges\":[{\"id\":\"ra\",\"from\":\"root\",\"to\":\"a\"},{\"id\":\"ab\",\"from\":\"a\",\"to\":\"b\"}]}",
  )
  let delta = match impact_delta(before, after, "root", "downstream") {
    Ok(value) => value
    Err(error) => fail(error)
  }
  assert_eq(delta.added, ["b"])
  assert_eq(delta.removed, [])
  assert_eq(delta.added_paths[0].path, ["root", "a", "b"])
  let removed_root = match impact_delta(before, after, "root", "upstream") {
    Ok(value) => value
    Err(error) => fail(error)
  }
  assert_eq(removed_root.added, [])
  assert_true(impact_delta(before, after, "absent", "downstream") is Err(_))
}

///|
test "three-way merge combines independent edits and reports same-ID conflicts" {
  let base = fixture("{\"nodes\":[{\"id\":\"a\"}],\"edges\":[]}")
  let left = fixture(
    "{\"nodes\":[{\"id\":\"a\"},{\"id\":\"left\"}],\"edges\":[]}",
  )
  let right = fixture(
    "{\"nodes\":[{\"id\":\"a\"},{\"id\":\"right\"}],\"edges\":[]}",
  )
  match merge_graphs(base, left, right) {
    Merged(graph) =>
      assert_eq(graph.nodes.map(n => n.id), ["a", "left", "right"])
    Conflicted(conflicts) => fail(conflicts.join(","))
  }
  let changed_left = fixture(
    "{\"nodes\":[{\"id\":\"a\",\"label\":\"left\"}],\"edges\":[]}",
  )
  let changed_right = fixture(
    "{\"nodes\":[{\"id\":\"a\",\"label\":\"right\"}],\"edges\":[]}",
  )
  match merge_graphs(base, changed_left, changed_right) {
    Merged(_) => fail("same-ID edits unexpectedly merged")
    Conflicted(conflicts) => assert_eq(conflicts, ["node:a"])
  }
}

///|
test "Markdown input ordering and unrelated files do not change existing edge IDs" {
  let docs : Array[MarkdownFile] = [
    {
      path: "b.md",
      content: "[real](c.md)\n```md\n[example](fake.md)\n```\n`[code](fake.md)`\n![image](photo.png)",
    },
    { path: "c.md", content: "# C", },
  ]
  let a = match markdown_graph(docs) {
    Ok(g) => g
    Err(e) => fail(e)
  }
  let b = match markdown_graph([docs[1], docs[0]]) {
    Ok(g) => g
    Err(e) => fail(e)
  }
  assert_eq(a.edges.length(), 1)
  assert_eq(graph_json(a), graph_json(b))
  let c = match
    markdown_graph([{ path: "a.md", content: "[other](c.md)", }, ..docs]) {
    Ok(g) => g
    Err(e) => fail(e)
  }
  assert_eq(diff(a, c).removed_edges.length(), 0)
}

///|
fn single_document(content : String) -> Graph raise Failure {
  // An import error fails the test instead of silently yielding an empty graph.
  match markdown_graph([{ path: "docs/index.md", content, }]) {
    Ok(graph) => graph
    Err(error) => fail(error)
  }
}

///|
test "fenced code blocks follow CommonMark fence length and closing rules" {
  // A longer fence may wrap shorter fences: the example link is code content.
  let wrapped = "````md\n```\n[example](fake.md)\n```\n````\n"
  assert_eq(single_document(wrapped).edges.length(), 0)
  // A shorter run never closes a longer opening fence.
  let short_close = "`````\n````\n[example](fake.md)\n```\n`````\n"
  assert_eq(single_document(short_close).edges.length(), 0)
  // Inside a block, a fence-like line carrying an info string is content.
  let info_string = "```text\n```js\n[example](fake.md)\n```\n"
  assert_eq(single_document(info_string).edges.length(), 0)
  // A tilde fence only closes on a line holding nothing but the fence.
  let trailing_text = "~~~md\n[example](fake.md)\n~~~ not a close\n[example](fake2.md)\n~~~\n"
  assert_eq(single_document(trailing_text).edges.length(), 0)
  // Fences indented inside list items still open and close.
  let indented = "1. Step\n\n   ````md\n   ```\n   [example](fake.md)\n   ```\n   ````\n"
  assert_eq(single_document(indented).edges.length(), 0)
  // Windows line endings neither leave a block open nor leak its content.
  let crlf = "````md\r\n```\r\n[example](fake.md)\r\n```\r\n````\r\n[real](c.md)\r\n"
  let crlf_edges = single_document(crlf).edges
  assert_eq(crlf_edges.length(), 1)
  assert_eq(crlf_edges[0].to, "docs/c.md")
}

///|
test "links outside fenced code blocks are still detected" {
  // Links after a properly closed long fence remain real references.
  let after_close = "````md\n```\n[example](fake.md)\n```\n````\n[real](c.md)\n"
  assert_eq(single_document(after_close).edges.length(), 1)
  // A backtick fence whose info string contains a backtick is not a fence.
  let not_a_fence = "``` run `tool` now\n[real](c.md)\n"
  assert_eq(single_document(not_a_fence).edges.length(), 1)
  // A genuinely missing target outside any fence is still reported.
  assert_true(
    find_node(single_document("[example](fake.md)"), "docs/fake.md") is Some(_),
  )
}

///|
test "deep graphs use iterative component and cycle traversal" {
  let nodes : Array[Node] = []
  let edges : Array[Edge] = []
  for i = 0; i < 2000; i = i + 1 {
    nodes.push({
      id: i.to_string(),
      kind: "node",
      label: "",
      source: "",
      properties: Json::empty_object(),
    })
    if i > 0 {
      edges.push({
        id: i.to_string(),
        from: (i - 1).to_string(),
        to: i.to_string(),
        kind: "edge",
        source: "",
        properties: Json::empty_object(),
      })
    }
  }
  let g = { nodes, edges, }
  assert_eq(strong_components(g).length(), 2000)
  assert_eq(cycle_witness(g).length(), 0)
}

///|
test "canonical sorted ids" {
  let g = fixture(
    "{\"nodes\":[{\"id\":\"root\"},{\"id\":\"right\"},{\"id\":\"left\"}],\"edges\":[]}",
  )
  assert_eq(canonical_graph(g).nodes.map(n => n.id), ["left", "right", "root"])
}

///|
test "PageRank conserves probability and ranks a destination above its source" {
  let graph = fixture(
    "{\"nodes\":[{\"id\":\"a\"},{\"id\":\"b\"}],\"edges\":[{\"from\":\"a\",\"to\":\"b\"}]}",
  )
  let result = match page_rank(graph, default_rank_options()) {
    Ok(ranks) => ranks
    Err(error) => fail(error)
  }
  assert_eq(result[0].node, "b")
  assert_true((result[0].score + result[1].score - 1.0).abs() < 0.00001)
  assert_true(
    page_rank(graph, { ..default_rank_options(), damping: 1.0, }) is Err(_),
  )
}

///|
test "k-core finds dense triangle and excludes a leaf" {
  let graph = fixture(
    "{\"nodes\":[{\"id\":\"a\"},{\"id\":\"b\"},{\"id\":\"c\"},{\"id\":\"leaf\"}],\"edges\":[{\"from\":\"a\",\"to\":\"b\"},{\"from\":\"b\",\"to\":\"c\"},{\"from\":\"c\",\"to\":\"a\"},{\"from\":\"c\",\"to\":\"leaf\"}]}",
  )
  let report = k_core(graph)
  assert_eq(report.degeneracy, 2)
  assert_eq(report.nodes.map(n => n.core), [2, 2, 2, 1])
}

///|
test "DOT exporter quotes identifiers and escapes labels" {
  let graph = fixture(
    "{\"nodes\":[{\"id\":\"a b\",\"label\":\"a \\\"quote\\\"\"},{\"id\":\"c\"}],\"edges\":[{\"id\":\"e\",\"from\":\"a b\",\"to\":\"c\"}]}",
  )
  let rendered = graph_dot(graph)
  assert_true(rendered.contains("\"a b\" -> \"c\""))
  assert_true(rendered.contains("[id=\"e\""))
}

///|
test "bridges exclude cycles and parallel edges" {
  let graph = fixture(
    "{\"nodes\":[{\"id\":\"a\"},{\"id\":\"b\"},{\"id\":\"c\"},{\"id\":\"tail\"}],\"edges\":[{\"id\":\"ab\",\"from\":\"a\",\"to\":\"b\"},{\"id\":\"bc\",\"from\":\"b\",\"to\":\"c\"},{\"id\":\"ca\",\"from\":\"c\",\"to\":\"a\"},{\"id\":\"ct\",\"from\":\"c\",\"to\":\"tail\"}]}",
  )
  assert_eq(bridges(graph), ["ct"])
  let parallel = fixture(
    "{\"nodes\":[{\"id\":\"a\"},{\"id\":\"b\"}],\"edges\":[{\"id\":\"one\",\"from\":\"a\",\"to\":\"b\"},{\"id\":\"two\",\"from\":\"a\",\"to\":\"b\"}]}",
  )
  assert_eq(bridges(parallel), [])
}
