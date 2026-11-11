///|
/// An edge whose removal increases the number of weak components.
/// Parallel edges are kept as separate undirected links.
pub fn bridges(graph : Graph) -> Array[String] {
  let graph = canonical_graph(graph)
  let nodes = graph.nodes
  let edges = graph.edges
  let index : Map[String, Int] = Map([])
  for i = 0; i < nodes.length(); i = i + 1 {
    index[nodes[i].id] = i
  }
  let adjacency : Array[Array[(Int, Int)]] = Array::makei(nodes.length(), _ => {
    []
  })
  for i = 0; i < edges.length(); i = i + 1 {
    let a = index.get(edges[i].from).unwrap()
    let b = index.get(edges[i].to).unwrap()
    adjacency[a].push((b, i))
    adjacency[b].push((a, i))
  }
  let discovery = Array::make(nodes.length(), -1)
  let low = Array::make(nodes.length(), -1)
  let parent = Array::make(nodes.length(), -1)
  let parent_edge = Array::make(nodes.length(), -1)
  let found : Array[String] = []
  let mut clock = 0
  for root = 0; root < nodes.length(); root = root + 1 {
    if discovery[root] != -1 {
      continue
    }
    discovery[root] = clock
    low[root] = clock
    clock = clock + 1
    let stack : Array[(Int, Int)] = [(root, 0)]
    while stack.length() > 0 {
      let (v, next_index) = stack.pop().unwrap()
      if next_index == adjacency[v].length() {
        if parent[v] != -1 {
          let p = parent[v]
          if low[v] > discovery[p] {
            found.push(edges[parent_edge[v]].id)
          }
          if low[v] < low[p] {
            low[p] = low[v]
          }
        }
        continue
      }
      stack.push((v, next_index + 1))
      let (neighbor, edge_id) = adjacency[v][next_index]
      if edge_id == parent_edge[v] {
        continue
      }
      if discovery[neighbor] == -1 {
        parent[neighbor] = v
        parent_edge[neighbor] = edge_id
        discovery[neighbor] = clock
        low[neighbor] = clock
        clock = clock + 1
        stack.push((neighbor, 0))
      } else if discovery[neighbor] < low[v] {
        low[v] = discovery[neighbor]
      }
    }
  }
  order_strings(found)
  found
}
