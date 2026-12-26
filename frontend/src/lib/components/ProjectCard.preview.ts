import {projects} from '#lib/fixtures';
export default {project:projects[0],onOpen:()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'project'}))};
export const variants={garden:{project:projects[1]},art:{project:projects[2]},long:{project:{...projects[1],title:'End-to-End Encryption is not the End of the Story: Security and Privacy Issues in Signal, WhatsApp & Co.'}},ai:{project:{...projects[2],ai:true}}};
