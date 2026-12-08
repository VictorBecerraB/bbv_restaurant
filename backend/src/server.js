'use strict';
const { openDb } = require('./db');
const { createApp } = require('./app');

const PORT = Number(process.env.PORT || 3000);
const DB_FILE = process.env.DB_FILE || 'bbv.db';
const SECRET = process.env.JWT_SECRET || 'dev-secret-cambiar';
if (!process.env.JWT_SECRET) console.warn('Aviso: usando JWT_SECRET de desarrollo. Define JWT_SECRET en producción.');

const app = createApp(openDb(DB_FILE), { jwtSecret: SECRET });
app.listen(PORT, '0.0.0.0', () => console.log(`BBV API en http://localhost:${PORT}/api/v1 (base: ${DB_FILE})`));
