import { Body, Controller, Get, Post } from '@nestjs/common';
import { ApiTags } from '@nestjs/swagger';
import { Throttle } from '@nestjs/throttler';
import { Public } from '../common/decorators.js';
import { PlannerAssistantService, type AssistantRequest } from './planner-assistant.service.js';

@ApiTags('planner')
@Controller('planner')
export class PlannerController {
  constructor(private readonly assistant: PlannerAssistantService) {}

  /** Whether the app should offer to plan by chatting. */
  @Public()
  @Get('assistant')
  status() {
    return { available: this.assistant.available() };
  }

  @Public()
  @Throttle({ default: { limit: 8, ttl: 60_000 } })
  @Post('assistant')
  ask(@Body() body: AssistantRequest) {
    return this.assistant.ask(body);
  }
}
