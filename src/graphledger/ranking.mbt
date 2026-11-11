///|
/// PageRank convergence settings. Set tolerance to zero for a fixed number of
/// iterations; use tolerance > 0 to stop once the L1 score change is small.
pub(all) struct RankOptions {
  damping : Double
  iterations : Int
  tolerance : Double
} derive(ToJson)

///|
pub extend RankOptions with ToJson::{to_json}

///|
pub(all) struct NodeRank {
  node : String
  score : Double
} derive(ToJson)

///|
pub extend NodeRank with ToJson::{to_json}

///|
pub fn default_rank_options() -> RankOptions {
  { damping: 0.85, iterations: 50, tolerance: 0.000001, }
}

///|
/// Deterministic PageRank with dangling mass redistributed uniformly.
/// Parallel edges count as separate transitions.
pub fn page_rank(
  graph : Graph,
  options : RankOptions,
) -> Result[Array[NodeRank], String] {
  if !(options.damping > 0.0 && options.damping < 1.0) {
    return Err("damping must be between 0 and 1")
  }
  if options.iterations < 1 || options.iterations > 1000 {
    return Err("iterations must be in 1..1000")
  }
  if !(options.tolerance >= 0.0 && options.tolerance < 1.0) {
    return Err("tolerance must be in [0,1)")
  }
  let graph = canonical_graph(graph)
  let n = graph.nodes.length()
  if n == 0 {
    return Ok([])
  }
  let ids = graph.nodes.map(node => node.id)
  let positions : Map[String, Int] = Map([])
  for i = 0; i < n; i = i + 1 {
    positions[ids[i]] = i
  }
  let outgoing = Array::make(n, 0)
  let incoming : Array[Array[Int]] = Array::makei(n, _ => [])
  for edge in graph.edges {
    let source = positions.get(edge.from).unwrap()
    let target = positions.get(edge.to).unwrap()
    outgoing[source] = outgoing[source] + 1
    incoming[target].push(source)
  }
  let mut scores = Array::make(n, 1.0 / n.to_double())
  let base = (1.0 - options.damping) / n.to_double()
  let mut iteration = 0
  let mut converged = false
  while iteration < options.iterations && !converged {
    let mut dangling = 0.0
    for i = 0; i < n; i = i + 1 {
      if outgoing[i] == 0 {
        dangling = dangling + scores[i]
      }
    }
    let next = Array::make(n, base + options.damping * dangling / n.to_double())
    for target = 0; target < n; target = target + 1 {
      for source in incoming[target] {
        next[target] = next[target] +
          options.damping * scores[source] / outgoing[source].to_double()
      }
    }
    let mut error = 0.0
    for i = 0; i < n; i = i + 1 {
      error = error + (next[i] - scores[i]).abs()
    }
    scores = next
    iteration = iteration + 1
    converged = options.tolerance > 0.0 && error <= options.tolerance
  }
  let result = Array::makei(n, i => { node: ids[i], score: scores[i], })
  for i = 1; i < result.length(); i = i + 1 {
    let current = result[i]
    let mut j = i
    while j > 0 &&
          (
            current.score > result[j - 1].score ||
            (
              current.score == result[j - 1].score &&
              string_before(current.node, result[j - 1].node)
            )
          ) {
      result[j] = result[j - 1]
      j = j - 1
    }
    result[j] = current
  }
  Ok(result)
}
