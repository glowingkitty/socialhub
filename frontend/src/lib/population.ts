import type {Person} from './types';

const firstNames=['Ada','Elias','Leonie','Milan','Jules','Samira','Felix','Nele','Robin','Maya','Toni','Yara','Oscar','Liv','Alexis','Daria','Finn','Romy','Kai','Zoe','Ida','Theo','Alma','Luis'];
const surnames=['Sommer','Winter','Berg','Keller','Roth','Voss','Neumann','Brandt','Wolf','Seidel','Koch','Hartmann','Schulz','Wendt','Krüger','Blum','Otto','Fuchs','Engel','Lorenz'];
const cities=['Berlin','Berlin','Berlin','Berlin','Potsdam','Leipzig','Dresden','Hamburg'];
const avatars=['marco','lena','christopher','amina','jonas','sofia','noah','ellie'];
const covers=['workshop','art','craft','garden','cycling','dinner','city','makerspace'];
const interests=[['Making','Design','Community'],['Art','Drawing','Coffee'],['Gardening','Photography','Food'],['Cycling','Repair','Outdoors'],['Cooking','Ceramics','Music'],['Woodwork','Design','Tea']];
/** Fictional, deterministic examples. IDs and identity remain stable as the size changes. */
export function examplePopulation(count:number):Person[]{
 return Array.from({length:Math.min(480,Math.max(0,Math.floor(count)))},(_,index)=>{
  const city=cities[index%cities.length],name=`${firstNames[index%firstNames.length]} ${surnames[Math.floor(index/firstNames.length)%surnames.length]}`;
  return {id:`example-person-${index+1}`,name,handle:`example.${index+1}`,location:city,homeCity:city,currentCity:city,country:'Germany',avatar:`/images/${avatars[index%avatars.length]}.jpg`,cover:`/images/${covers[(index*3)%covers.length]}.jpg`,tagline:'Small projects, good company.',about:`A fictional community member in ${city}. I enjoy sharing ideas, making things, and meeting familiar faces at local gatherings.`,connected:true,following:index%3!==0,closeFriend:index%7===0,mutual:1+index%12,interests:[...interests[index%interests.length]]};
 });
}

export function isPopulationPersonId(id:string):boolean {
 const match=/^example-person-([1-9]\d*)$/.exec(id);
 return !!match&&Number(match[1])<=480;
}
