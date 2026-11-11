///|
fn order_strings(values : Array[String]) -> Unit {
  for i = 1; i < values.length(); i = i + 1 {
    let current = values[i]
    let mut j = i
    while j > 0 && string_before(current, values[j - 1]) {
      values[j] = values[j - 1]
      j = j - 1
    }
    values[j] = current
  }
}

///|
fn order_nodes(values : Array[Node]) -> Unit {
  for i = 1; i < values.length(); i = i + 1 {
    let current = values[i]
    let mut j = i
    while j > 0 && string_before(current.id, values[j - 1].id) {
      values[j] = values[j - 1]
      j = j - 1
    }
    values[j] = current
  }
}

///|
fn order_edges(values : Array[Edge]) -> Unit {
  for i = 1; i < values.length(); i = i + 1 {
    let current = values[i]
    let mut j = i
    while j > 0 && string_before(current.id, values[j - 1].id) {
      values[j] = values[j - 1]
      j = j - 1
    }
    values[j] = current
  }
}
