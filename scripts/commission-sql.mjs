import './local-env.mjs';
import { readSettings } from '../server/settings.mjs';

const { DEFAULT_COMMISSION_PERCENT: commission } = readSettings();
console.log(`update market_private.settings set commission_pct = ${commission} where singleton;`);
