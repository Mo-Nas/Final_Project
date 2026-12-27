#include "config.h"

#include <avr/io.h>
#include <util/delay.h>

#include "BIT_MATH.h"
#include "LCD.h"


void lcd_command(unsigned char cmnd){
	LCD_PORT = cmnd;
	CLR_BIT(LCD_EN_PORT, LCD_RS); //RS = 0 for command
	CLR_BIT(LCD_EN_PORT, LCD_RW); //RW = 0 for write
	SET_BIT(LCD_EN_PORT, LCD_EN); //E: Put LCD_EN_PORT bit 2 HIGH
	_delay_us (1); //wait to make enable wide
	CLR_BIT(LCD_EN_PORT, LCD_EN); // Put LCD_EN_PORT bit 5 LOW
	_delay_us (100);
}

void lcd_init (){
	LCD_DDR = 0xFF; // Data PORT
	SET_BIT(LCD_EN_DDR, LCD_RS); // Control PORT
	SET_BIT(LCD_EN_DDR, LCD_RW); // Control PORT
	SET_BIT(LCD_EN_DDR, LCD_EN); // Control PORT

	//JTAG disable
	MCUCSR |= (1<<JTD);
	MCUCSR |= (1<<JTD);

	SET_BIT(LCD_EN_PORT, LCD_EN );// E: Put LCD_EN_PORT bit 2 HIGH
	_delay_ms (2);
	lcd_command(0x38);	// 8-bit mode, 2 lines, 5x7 font
	lcd_command(0x0E);	// Display ON, cursor ON
	lcd_command(0x01);	// Clear display
	_delay_ms (2);
	lcd_command (0x06); // Auto-increment cursor
}

void lcd_data(unsigned char data)
{
	LCD_PORT = data; //send cmnd to data port
	SET_BIT(LCD_EN_PORT, LCD_RS ); //RS = 1 for data
	CLR_BIT(LCD_EN_PORT, LCD_RW ); //RW = 0 for write
	SET_BIT(LCD_EN_PORT, LCD_EN );// E: Put LCD_EN_PORT bit 2 HIGH
	_delay_us (1); //wait to make enable wide
	CLR_BIT(LCD_EN_PORT, LCD_EN ); // Put LCD_EN_PORT bit 5 LOW
	_delay_us (100);//wait to make enable wide
}

void lcd_print (char * str)
{ // send string as pointer of char
	while (*str) {
        lcd_data(*str++);
    }
}