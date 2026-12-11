export interface DocumentTestFile {
  name: string;
  mimeType: string;
  buffer: Buffer;
}
export const documentFiles: DocumentTestFile[];
export const svgFile: DocumentTestFile;
