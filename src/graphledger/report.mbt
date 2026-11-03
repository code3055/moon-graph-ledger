///|
fn md_cell(text : String) -> String {
  text
  .replace(old="&", new="&amp;")
  .replace(old="<", new="&lt;")
  .replace(old=">", new="&gt;")
  .replace(old="|", new="&#124;")
  .replace(old="\n", new=" ")
  .replace(old="\r", new=" ")
  .replace(old="`", new="&#96;")
}

///|
pub fn audit_markdown(report : AuditReport) -> String {
  let out = StringBuilder()
  out.write_string(
    "# MoonGraph Ledger audit\n\nFingerprint: `" + report.fingerprint + "`\n\n",
  )
  out.write_string(
    "Nodes: " +
    report.stats.node_count.to_string() +
    " · Edges: " +
    report.stats.edge_count.to_string() +
    " · Strong components: " +
    report.stats.strong_component_count.to_string() +
    "\n\n",
  )
  out.write_string(
    "| Rule | Severity | Explanation | Witness |\n| --- | --- | --- | --- |\n",
  )
  for item in report.findings {
    out.write_string(
      "| " +
      md_cell(item.rule) +
      " | " +
      md_cell(item.severity) +
      " | " +
      md_cell(item.message) +
      " | " +
      item.witness.map(md_cell).join(" → ") +
      " |\n",
    )
  }
  if report.findings.length() == 0 {
    out.write_string("\nNo findings.\n")
  }
  out.to_string()
}
