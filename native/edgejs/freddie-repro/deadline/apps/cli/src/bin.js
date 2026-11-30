import { readFileSync } from 'node:fs'
try {
  console.log('READ ' + (readFileSync(new URL(import.meta.url), 'utf8').length > 0))
} catch (error) {
  console.log('CAUGHT ' + String(error.message).slice(0, 100))
}
console.log('AFTER_CATCH')
