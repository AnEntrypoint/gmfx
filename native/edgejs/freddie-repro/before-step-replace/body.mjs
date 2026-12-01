import { agent } from 'fx:host/agent'
const baseUrl = process.env.FX_STEP_BASE
const turnAgent = agent({
  model: 'fake-model',
  tools: [],
  customProvider: {
    provider: { name: 'fake', baseUrl, protocol: 'openai-chat-completions', models: ['fake-model'] },
    credentials: async () => ({ apiKey: 'fake' }),
  },
  hooks: {
    beforeStep: async () => ({ replace: [{ role: 'user', content: 'TRUNCATED-HISTORY' }] }),
  },
})
const turn = turnAgent.session('step-replace', {}).prompt('say hi', { allowLoopback: true })
for await (const event of turn) void event
const result = await turn.result
console.log('STEP_DONE ' + result.stopReason)
