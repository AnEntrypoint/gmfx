import { activeRuntime } from './runtime.js'

const { zlib } = activeRuntime()

export const brotliCompress = zlib.brotliCompress
export const brotliCompressSync = zlib.brotliCompressSync
export const brotliDecompress = zlib.brotliDecompress
export const brotliDecompressSync = zlib.brotliDecompressSync
export const constants = zlib.constants
export const createZstdDecompress = zlib.createZstdDecompress
export const gzip = zlib.gzip
export const zstdCompress = zlib.zstdCompress
export const zstdDecompress = zlib.zstdDecompress
export const zstdDecompressSync = zlib.zstdDecompressSync
export default zlib
