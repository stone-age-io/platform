// Shared TextDecoder/TextEncoder instances, so callers do not create one per message.
export const Text_Decoder = new TextDecoder()
export const Text_Encoder = new TextEncoder()

export function decodeBytes(data: Uint8Array): string {
  return Text_Decoder.decode(data)
}

/**
 * A NUL byte near the start means binary, the test git uses. Text and JSON
 * never carry one, and every JPEG, PNG and WebP does.
 */
export function isBinary(data: Uint8Array): boolean {
  return data.subarray(0, 512).includes(0)
}

export function encodeString(str: string): Uint8Array {
  return Text_Encoder.encode(str)
}
