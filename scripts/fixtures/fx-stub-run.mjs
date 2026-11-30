import { writeFileSync } from 'node:fs'
import { startFxStubOpenAi } from './fx-stub-openai.mjs'
const [portFile, countFile] = process.argv.slice(2)
const stub = await startFxStubOpenAi()
writeFileSync(portFile, String(stub.port))
setInterval(() => writeFileSync(countFile, String(stub.streams.length)), 500)
