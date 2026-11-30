import { createServer } from 'node:http'
import { spawn, spawnSync } from 'node:child_process'
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const FX = process.env.FX_BIN
if (!FX) throw new Error('FX_BIN must name the fx binary')
const FREDDIE = process.env.FREDDIE_ROOT ?? '/workspace/freddie'
const CLEAN_PATH = '/usr/local/bin:/usr/bin:/bin'
if (spawnSync('sh', ['-c', 'command -v node'], { env: { PATH: CLEAN_PATH } }).status === 0) {
  throw new Error('node is on the clean PATH; the witness needs it absent')
}

const frame = (delta, finish) => 'data: ' + JSON.stringify({ id: 'c1', object: 'chat.completion.chunk', model: 'fake', choices: [{ index: 0, delta, finish_reason: finish ?? null }] }) + '\n\n'
const usage = 'data: ' + JSON.stringify({ id: 'c1', object: 'chat.completion.chunk', model: 'fake', choices: [], usage: { prompt_tokens: 5, completion_tokens: 2, total_tokens: 7 } }) + '\n\n'
const shapes = {
  streamed: [
    frame({ role: 'assistant', content: null }),
    frame({ tool_calls: [{ index: 0, id: 'call_1', type: 'function', function: { name: 'read_file', arguments: '' } }] }),
    frame({ tool_calls: [{ index: 0, function: { arguments: '{"pa' } }] }),
    frame({ tool_calls: [{ index: 0, function: { arguments: 'th":"a.txt"}' } }] }),
    frame({}, 'tool_calls'),
    usage,
    'data: [DONE]\n\n',
  ],
  whole: [
    frame({ role: 'assistant', content: 'looking' }),
    frame({ tool_calls: [{ index: 0, id: 'call_1', function: { name: 'read_file', arguments: JSON.stringify({ path: 'a.txt' }) } }] }),
    frame({}, 'tool_calls'),
    'data: [DONE]\n\n',
  ],
}
const answer = [
  frame({ role: 'assistant', content: '' }),
  frame({ content: 'FAKE-ANSWER' }),
  frame({}, 'stop'),
  'data: [DONE]\n\n',
]

async function runShape(name) {
  const requests = []
  const server = createServer((req, res) => {
    let body = ''
    req.on('data', (part) => { body += part })
    req.on('end', () => {
      const parsed = JSON.parse(body)
      requests.push(parsed)
      const followUp = parsed.messages?.some((message) => message.role === 'tool')
      res.writeHead(200, { 'content-type': 'text/event-stream' })
      res.end((followUp ? answer : shapes[name]).join(''))
    })
  })
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve))
  const work = mkdtempSync(join(tmpdir(), 'fx-tool-call-witness-'))
  const overlay = join(work, 'agent-fx.yml')
  writeFileSync(overlay, `- insert:
    - id: agent-fx
      name: '@freddie/freddie-agent-fx'
      config:
        providers:
          - name: deepseek-official
            baseUrl: http://127.0.0.1:${server.address().port}
            protocol: openai-chat-completions
            models: [deepseek-v4-flash]
            credentialRef: DEEPSEEK_API_KEY
`)
  const child = spawn(FX, ['freddie', '--js-root', FREDDIE, '--permission-mode', 'yolo', '--patch', overlay, '--profile', 'headless', 'say hi'], {
    env: { PATH: CLEAN_PATH, HOME: join(work, 'h'), FREDDIE_HOME: join(work, 'home'), DEEPSEEK_API_KEY: 'fake', DEEPSEEK_BASE_URL: `http://127.0.0.1:${server.address().port}` },
    stdio: ['ignore', 'pipe', 'pipe'],
  })
  let stdout = ''
  let stderr = ''
  child.stdout.on('data', (part) => { stdout += part })
  child.stderr.on('data', (part) => { stderr += part })
  const code = await new Promise((resolve) => child.on('exit', resolve))
  server.close()
  rmSync(work, { recursive: true, force: true })
  const problems = []
  if (code !== 0) problems.push(`exit code ${code}: ${stderr.slice(0, 300)}`)
  const followUp = requests.find((request) => request.messages?.some((message) => message.role === 'tool'))
  if (followUp === undefined) problems.push(`no follow-up request carried a tool result (requests ${requests.length})`)
  else {
    const assistant = followUp.messages.find((message) => message.role === 'assistant' && Array.isArray(message.tool_calls))
    const call = assistant?.tool_calls?.[0]
    if (call?.function?.name !== 'read_file') problems.push('the assistant message does not carry the read_file call: ' + JSON.stringify(assistant ?? null).slice(0, 300))
    if (call?.function?.arguments !== '{"path":"a.txt"}' && call?.function?.arguments !== '{"pa' + 'th":"a.txt"}') problems.push('the arguments were not joined: ' + JSON.stringify(call?.function?.arguments ?? null))
    const result = followUp.messages.find((message) => message.role === 'tool')
    if (result?.tool_call_id !== 'call_1') problems.push('the tool result does not answer call_1: ' + JSON.stringify(result ?? null).slice(0, 200))
  }
  if (!stdout.includes('FAKE-ANSWER')) problems.push('stdout lacks the final answer: ' + JSON.stringify(stdout.slice(0, 200)))
  return problems.map((problem) => name + ': ' + problem)
}

const problems = [...await runShape('streamed'), ...await runShape('whole')]
if (problems.length > 0) {
  console.log('TOOL_CALL_WITNESS_FAILED ' + JSON.stringify(problems))
  process.exit(1)
}
console.log('tool-call-witness: a streamed tool call (arguments in pieces) and a whole-delta tool call each became one read_file call with its arguments, and each result reached the next request')
