import { defineConfig } from '@playwright/test';
export default defineConfig({
 testDir:'./tests', fullyParallel:false, workers:1, retries:0, timeout:30000,
 expect:{timeout:8000}, reporter:[['list'],['html',{outputFolder:'test-results/report',open:'never'}]],
 outputDir:'test-results/browser',
 use:{baseURL:'http://127.0.0.1:5187',trace:'retain-on-failure',video:'retain-on-failure',screenshot:'only-on-failure'},
 projects:[{name:'phone',use:{viewport:{width:390,height:844}}},{name:'laptop',use:{viewport:{width:1440,height:900}}}],
 webServer:{command:'pnpm dev',url:'http://127.0.0.1:5187/people',reuseExistingServer:true,timeout:90000}
});
