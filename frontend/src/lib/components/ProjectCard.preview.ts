import {projects} from '#lib/fixtures';
export default {project:projects[0],onOpen:()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'project'}))};
export const variants={garden:{project:projects[1]},art:{project:projects[2]},ai:{project:{...projects[2],ai:true}}};
