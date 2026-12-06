import { ArgumentsHost, BadRequestException } from '@nestjs/common';
import { HttpExceptionFilter } from './http-exception.filter';

function hostFor(response: { status: jest.Mock; json: jest.Mock }): ArgumentsHost {
  return {
    switchToHttp: () => ({ getResponse: () => response, getRequest: () => ({ headers: {} }) }),
  } as unknown as ArgumentsHost;
}

interface Envelope {
  error: { code: string; message: string };
}

function run(exception: unknown): { status: number; body: Envelope } {
  const response = { status: jest.fn(), json: jest.fn() };
  response.status.mockReturnValue(response);
  new HttpExceptionFilter().catch(exception, hostFor(response));
  const [status] = response.status.mock.calls[0] as [number];
  const [body] = response.json.mock.calls[0] as [Envelope];
  return { status, body };
}

describe('HttpExceptionFilter', () => {
  it('answers a body-parser size error with 413, not 500', () => {
    const error = Object.assign(new Error('request entity too large'), { status: 413, type: 'entity.too.large' });
    const { status, body } = run(error);
    expect(status).toBe(413);
    expect(body.error.code).toBe('PAYLOAD_TOO_LARGE');
  });

  it('answers malformed JSON with 400', () => {
    const error = Object.assign(new SyntaxError('Unexpected token'), { status: 400, type: 'entity.parse.failed' });
    expect(run(error).status).toBe(400);
  });

  it('keeps an unexpected error at 500', () => {
    expect(run(new Error('boom')).status).toBe(500);
  });

  it('keeps an HttpException status', () => {
    expect(run(new BadRequestException('bad')).status).toBe(400);
  });
});
