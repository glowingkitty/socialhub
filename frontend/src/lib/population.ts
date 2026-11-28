import type {Person} from './types';
import {demoPhoto} from './media';

// First names only, unique for every population size: single names
// first, then hyphenated double first names.
const firstNames=['Ada','Elias','Leonie','Milan','Jules','Samira','Felix','Nele','Rasmus','Maya','Toni','Yara','Oscar','Liv','Alexis','Daria','Finn','Romy','Kai','Zoe','Ida','Theo','Alma','Luis','Hanna','Jonte','Clara','Emir','Paula','Malte','Selma','Arne','Frieda','Levin','Juna','Matteo','Greta','Nils','Lotta','Anton','Merle','Henri','Thea','Bruno','Ella','Moritz','Rosa','Jasper','Wanda','Karim','Edda','Linus','Till','Smilla','Aaron','Inga','Jakob','Mila','Ole','Fenja','Rafael','Marta','Vincent','Ronja','Lia','Tarek','Alva','Fritz','Kira','Benno','Isa','Jannis','Leni','Mats','Svea','Piet','Amira','Lasse','Elif','Konstantin','Tilda','Mika','Hedda','Joel','Insa','Valentin','Lou','Hugo','Ylva','Carl','Jella','Bastian','Neele','Gustav','Esra','Ludwig','Rieke'];
const cities=['Berlin','Berlin','Berlin','Berlin','Potsdam','Leipzig','Dresden','Hamburg'];
const avatars=['marco','lena','christopher','amina','jonas','sofia','noah','ellie'];
const covers=['workshop','art','craft','garden','cycling','dinner','city','makerspace'];
const interests=[['making','design','community_building'],['art','drawing','coffee'],['gardening','photography','food'],['cycling','repair','outdoors'],['cooking','ceramics','music'],['woodworking','design','tea'],['climbing','hiking','board_games'],['running','reading','film']];
function populationName(index:number):string{
 const count=firstNames.length;
 if(index<count)return firstNames[index];
 const pair=index-count,first=pair%count,second=(first+1+Math.floor(pair/count))%count;
 return `${firstNames[first]}-${firstNames[second]}`;
}
/** Fictional, deterministic examples (demo filler, never connections; see demo-filler.ts). IDs and identity remain stable as the size changes. */
export function examplePopulation(count:number):Person[]{
 return Array.from({length:Math.min(480,Math.max(0,Math.floor(count)))},(_,index)=>{
  const city=cities[index%cities.length],name=populationName(index);
  return {id:`example-person-${index+1}`,name,handle:`example.${index+1}`,location:city,homeCity:city,currentCity:null,country:'Germany',dummy:true,avatar:demoPhoto(avatars[index%avatars.length]),cover:demoPhoto(covers[(index*3)%covers.length]),tagline:'Small projects, good company.',about:`A fictional community member in ${city}. I enjoy sharing ideas, making things, and meeting familiar faces at local gatherings.`,connected:false,following:index%3!==0,closeFriend:false,mutual:1+index%12,interests:[...interests[index%interests.length]]};
 });
}

export function isPopulationPersonId(id:string):boolean {
 const match=/^example-person-([1-9]\d*)$/.exec(id);
 return !!match&&Number(match[1])<=480;
}
