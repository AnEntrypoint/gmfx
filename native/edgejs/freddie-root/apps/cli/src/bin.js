import host from 'fx:host';
import { label } from '../lib/label.js';
console.log('FRED_HOST ' + typeof host);
console.log('FRED_LABEL ' + label);
console.log('FRED_ARGV ' + JSON.stringify(process.argv.slice(2)));
