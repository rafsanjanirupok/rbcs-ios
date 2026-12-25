// window.print() does nothing in an app's web view: hand it to Apple's print sheet.
window.print = () => { window.dispatchEvent(new Event('beforeprint')); window.webkit.messageHandlers.rbcsPrint.postMessage(document.title); };
