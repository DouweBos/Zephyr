declare module "*.sql" {
  const text: string;
  export default text;
}
declare module "sql.js/dist/sql-asm.js" {
  const init: (config?: unknown) => Promise<unknown>;
  export default init;
}
