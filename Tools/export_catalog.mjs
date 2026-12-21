import { ASSETS, ITEMS, UNLOCK_DATA, JOBS, BROKEN_HOBAGI_SOUNDS } from '../../MySweetSpeaki/config.js';
import { MESSAGES } from '../../MySweetSpeaki/config/messages.js';

const catalog = {
    assets: ASSETS,
    items: ITEMS,
    unlockData: UNLOCK_DATA,
    jobs: JOBS,
    brokenHobagiSounds: BROKEN_HOBAGI_SOUNDS,
    messages: MESSAGES
};

print(JSON.stringify(catalog, null, 2));
