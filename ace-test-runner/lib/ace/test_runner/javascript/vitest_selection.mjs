export class ExactSelectionError extends Error {}

export function caseIdentity(test) {
  return JSON.stringify([test.project, test.environment, test.file, test.suite_path, test.name, test.parameter_row]);
}

function chooseUnique(candidates, label, file) {
  if (candidates.length !== 1) {
    throw new ExactSelectionError(`${label} resolved to ${candidates.length} Vitest cases in ${file}. Select that file explicitly.`);
  }
  return candidates[0];
}

// Native IDs are assigned by the current collection, never by a saved position.
export function selectExact(specs, cases, group) {
  const exact = Boolean(group.lines || group.native_cases);
  if (!exact) return { specs, selected: cases };

  const selected = [];
  for (const [file, lines] of Object.entries(group.lines ?? {})) {
    for (const line of lines) {
      const candidates = cases.filter((test) => test.file === file && test.line === line);
      selected.push(chooseUnique(candidates, `${file}:${line}`, file));
    }
  }
  for (const previous of group.native_cases ?? []) {
    const candidates = cases.filter((test) => caseIdentity(test) === caseIdentity(previous));
    selected.push(chooseUnique(candidates, [...previous.suite_path, previous.name].join(" > "), previous.file));
  }
  const selectedIds = new Set(selected.map((test) => test.engine_id));
  if (!selected.length || selected.length !== selectedIds.size) {
    throw new ExactSelectionError("Vitest selection is empty or selects the same case more than once");
  }
  const qualified = specs.map((spec) => {
    const ids = selected.filter((test) => test.file === spec.moduleId).map((test) => test.engine_id);
    if (!ids.length) {
      throw new ExactSelectionError(`No eligible Vitest IDs for ${spec.moduleId}. Select that file explicitly.`);
    }
    return spec.project.createSpecification(spec.moduleId, { testIds: ids }, spec.pool);
  });
  return { specs: qualified, selected };
}
