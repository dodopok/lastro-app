// Os serviços do Apps Script que o script do Gmail usa, de mentira.
export function google() {
  const triggers = [], props = new Map(), add = (name) => ({ create: () => triggers.push({ getHandlerFunction: () => name }) });
  return { triggers, props, api: {
    ScriptApp: { getProjectTriggers: () => [...triggers], deleteTrigger: (t) => triggers.splice(triggers.indexOf(t), 1), newTrigger: (name) => ({ timeBased: () => ({ everyHours: () => add(name), after: () => add(name) }) }) },
    PropertiesService: { getScriptProperties: () => ({ getProperty: (k) => props.get(k) ?? null, setProperty: (k, v) => props.set(k, v), deleteProperty: (k) => props.delete(k) }) },
    LockService: { getScriptLock: () => ({ tryLock: () => true, releaseLock() {} }) },
  } };
}
