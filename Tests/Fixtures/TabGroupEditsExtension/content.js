if (new URL(location.href).searchParams.get('n') === 'gamma') chrome.runtime.sendMessage('group').catch(console.error);
// Tells the worker that this page has its script.
chrome.runtime.onMessage.addListener(() => {});
