const installKey = "ai.desertant.usage.deviceId";

/** The SDK's synchronous storage interface, backed by browser-local IndexedDB. */
export async function photoLicenseStore() {
  const database = await new Promise<IDBDatabase>((resolve, reject) => {
    const request = indexedDB.open("socialhub-private-photo-license", 1);
    request.onupgradeneeded = () => request.result.createObjectStore("licensing");
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(new Error("image_check_unavailable"));
  });
  const values = new Map<string, string>();
  const installId = await new Promise<string>((resolve, reject) => {
    const transaction = database.transaction("licensing", "readwrite");
    const store = transaction.objectStore("licensing");
    const entries = store.openCursor();
    entries.onsuccess = () => {
      const cursor = entries.result;
      if (cursor) {
        values.set(String(cursor.key), String(cursor.value));
        cursor.continue();
      } else if (!values.has(installKey)) {
        const id = crypto.randomUUID();
        store.add(id, installKey);
        values.set(installKey, id);
      }
    };
    transaction.oncomplete = () => resolve(values.get(installKey)!);
    transaction.onabort = () => reject(new Error("image_check_unavailable"));
  });
  return {
    installId: () => installId,
    getItem: (key: string) => values.get(key) ?? null,
    setItem(key: string, value: string) {
      if (key === installKey) return;
      values.set(key, value);
      database.transaction("licensing", "readwrite").objectStore("licensing").put(value, key);
    },
  };
}
