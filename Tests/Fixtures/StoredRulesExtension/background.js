// One rule, for an address no page asks for: having any is what makes Chromium read them back at the next start.
const api = chrome.declarativeWebRequest;
api.onRequest.removeRules(["kept"], () => api.onRequest.addRules([{
  id: "kept",
  conditions: [new api.RequestMatcher({ url: { hostEquals: "nowhere.example" } })],
  actions: [new api.CancelRequest()],
}], () => console.log("stored rules: " + (chrome.runtime.lastError ? chrome.runtime.lastError.message : "kept"))));
chrome.webRequest.onBeforeRequest.addListener(() => {}, { urls: ["http://127.0.0.1/*"] });
