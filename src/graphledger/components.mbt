///|
/// Strong components use iterative Kosaraju traversal: no recursive call
/// stack, O(V+E) traversal after deterministic record ordering.
pub fn strong_components(graph : Graph) -> Array[Array[String]] {
  let graph = canonical_graph(graph)
  let forward : Map[String, Array[String]] = Map([])
  let reverse : Map[String, Array[String]] = Map([])
  for node in graph.nodes {
    forward[node.id] = []
    reverse[node.id] = []
  }
  for edge in graph.edges {
    forward.get(edge.from).unwrap().push(edge.to)
    reverse.get(edge.to).unwrap().push(edge.from)
  }
  let seen : Map[String, Bool] = Map([])
  let finished : Array[String] = []
  for node in graph.nodes {
    if seen.contains(node.id) {
      continue
    }
    let stack : Array[(String, Bool)] = [(node.id, false)]
    while stack.length() > 0 {
      let (current, exiting) = stack.pop().unwrap()
      if exiting {
        finished.push(current)
      } else if !seen.contains(current) {
        seen[current] = true
        stack.push((current, true))
        for next in forward.get(current).unwrap() {
          if !seen.contains(next) {
            stack.push((next, false))
          }
        }
      }
    }
  }
  let assigned : Map[String, Bool] = Map([])
  let components : Array[Array[String]] = []
  while finished.length() > 0 {
    let root = finished.pop().unwrap()
    if assigned.contains(root) {
      continue
    }
    let component : Array[String] = []
    let queue = [root]
    assigned[root] = true
    let mut cursor = 0
    while cursor < queue.length() {
      let current = queue[cursor]
      cursor += 1
      component.push(current)
      for next in reverse.get(current).unwrap() {
        if !assigned.contains(next) {
          assigned[next] = true
          queue.push(next)
        }
      }
    }
    order_strings(component)
    components.push(component)
  }
  for i = 1; i < components.length(); i = i + 1 {
    let current = components[i]
    let mut j = i
    while j > 0 && string_before(current[0], components[j - 1][0]) {
      components[j] = components[j - 1]
      j = j - 1
    }
    components[j] = current
  }
  components
}

///|
/// One closed, directed walk witnessing a cycle, or [] for a DAG.
/// Stack frames track the next neighbor to visit, preserving DFS ancestry.
pub fn cycle_witness(graph : Graph) -> Array[String] {
  let graph = canonical_graph(graph)
  let adjacency : Map[String, Array[String]] = Map([])
  for node in graph.nodes {
    adjacency[node.id] = []
  }
  for edge in graph.edges {
    adjacency.get(edge.from).unwrap().push(edge.to)
  }
  for _, neighbors in adjacency {
    order_strings(neighbors)
  }
  let state : Map[String, Int] = Map([])
  let parent : Map[String, String] = Map([])
  for node in graph.nodes {
    if state.contains(node.id) {
      continue
    }
    state[node.id] = 1
    let stack : Array[(String, Int)] = [(node.id, 0)]
    while stack.length() > 0 {
      let (current, index) = stack.pop().unwrap()
      let neighbors = adjacency.get(current).unwrap()
      if index == neighbors.length() {
        state[current] = 2
        continue
      }
      stack.push((current, index + 1))
      let next = neighbors[index]
      match state.get(next) {
        Some(1) => {
          let backward = [current]
          let mut ancestor = current
          while ancestor != next {
            ancestor = parent.get(ancestor).unwrap()
            backward.push(ancestor)
          }
          let path : Array[String] = []
          while backward.length() > 0 {
            path.push(backward.pop().unwrap())
          }
          path.push(next)
          return path
        }
        None => {
          parent[next] = current
          state[next] = 1
          stack.push((next, 0))
        }
        _ => ()
      }
    }
  }
  []
}
