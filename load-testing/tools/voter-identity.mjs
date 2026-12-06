export const CODE_START = parseInt(process.env.CODE_START || "290000001", 10);
export const EMAIL_DOMAIN = process.env.EMAIL_DOMAIN || "votium.com";
export const PROGRAM_CODE = process.env.PROGRAM_CODE || "3743";

const FIRST_NAME = "Load";
const LAST_NAME = "Test";

// Regla del sistema: 2 primeras letras del nombre (mayúscula) + código + 2 primeras del apellido (mayúscula)
export function identity(index) {
  const code = String(CODE_START + index);
  return {
    studentCode: code,
    firstName: FIRST_NAME,
    lastName: LAST_NAME,
    programCode: PROGRAM_CODE,
    email: `loadtest.${code}@${EMAIL_DOMAIN}`,
    password: `${FIRST_NAME.slice(0, 2).toUpperCase()}${code}${LAST_NAME.slice(0, 2).toUpperCase()}`,
  };
}
